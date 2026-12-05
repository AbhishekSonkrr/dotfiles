#!/usr/bin/env python3
"""Fetch and parse one or more iCal (.ics) feeds (including Google Calendar secret URLs) into JSON."""

import datetime
import json
import re
import sys
import urllib.error
import urllib.request
from zoneinfo import ZoneInfo

LOCAL_TZ = datetime.datetime.now().astimezone().tzinfo

WINDOWS_TZ_MAP = {
    "India Standard Time": "Asia/Kolkata",
    "UTC": "UTC",
    "Coordinated Universal Time": "UTC",
    "Pacific Standard Time": "America/Los_Angeles",
    "Mountain Standard Time": "America/Denver",
    "Central Standard Time": "America/Chicago",
    "Eastern Standard Time": "America/New_York",
    "GMT Standard Time": "Europe/London",
    "W. Europe Standard Time": "Europe/Berlin",
    "Central European Standard Time": "Europe/Berlin",
    "Tokyo Standard Time": "Asia/Tokyo",
    "China Standard Time": "Asia/Shanghai",
    "AUS Eastern Standard Time": "Australia/Sydney",
}

WEEKDAY_MAP = {
    "MO": 0,
    "TU": 1,
    "WE": 2,
    "TH": 3,
    "FR": 4,
    "SA": 5,
    "SU": 6,
}

URL_RE = re.compile(r"https?://[^\s<>\"')]+")


def unfold_ics(raw: str) -> list[str]:
    """Unfold RFC 5545 folded lines."""
    lines = []
    for line in raw.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if line.startswith((" ", "\t")) and lines:
            lines[-1] += line[1:]
        else:
            lines.append(line)
    return lines


def unescape_text(val: str) -> str:
    return (
        val.replace("\\n", "\n")
        .replace("\\N", "\n")
        .replace("\\,", ",")
        .replace("\\;", ";")
        .replace("\\\\", "\\")
        .strip()
    )


def resolve_tz(tzid: str | None) -> datetime.tzinfo:
    if not tzid:
        return LOCAL_TZ
    mapped = WINDOWS_TZ_MAP.get(tzid, tzid)
    try:
        return ZoneInfo(mapped)
    except Exception:
        return LOCAL_TZ


def parse_ics_dt(value: str, params: dict[str, str]):
    """Return (dt_or_date, is_all_day)."""
    v = value.strip()
    is_date = params.get("VALUE", "").upper() == "DATE" or (len(v) == 8 and v.isdigit())
    if is_date:
        d = datetime.datetime.strptime(v[:8], "%Y%m%d").date()
        return d, True

    if v.endswith("Z"):
        dt = datetime.datetime.strptime(v[:15], "%Y%m%dT%H%M%S").replace(tzinfo=datetime.timezone.utc)
        return dt.astimezone(LOCAL_TZ), False

    tz = resolve_tz(params.get("TZID"))
    fmt = "%Y%m%dT%H%M%S" if len(v) >= 15 else "%Y%m%dT%H%M"
    dt = datetime.datetime.strptime(v[: len(fmt.replace("%Y", "2026").replace("%m", "01").replace("%d", "01").replace("%H", "00").replace("%M", "00").replace("%S", "00"))], fmt)
    return dt.replace(tzinfo=tz).astimezone(LOCAL_TZ), False


def parse_prop(line: str) -> tuple[str, dict[str, str], str] | None:
    if ":" not in line:
        return None
    head, val = line.split(":", 1)
    parts = head.split(";")
    name = parts[0].upper()
    params: dict[str, str] = {}
    for p in parts[1:]:
        if "=" in p:
            k, pv = p.split("=", 1)
            params[k.upper()] = pv.strip('"')
    return name, params, val


def parse_rrule(rule_str: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for item in rule_str.strip().split(";"):
        if "=" in item:
            k, v = item.split("=", 1)
            out[k.upper()] = v.upper()
    return out


def add_months(dt: datetime.datetime | datetime.date, months: int):
    year = dt.year + (dt.month - 1 + months) // 12
    month = (dt.month - 1 + months) % 12 + 1
    day = dt.day
    while day >= 1:
        try:
            return dt.replace(year=year, month=month, day=day)
        except ValueError:
            day -= 1
    return dt


def expand_occurrences(ev: dict, win_start: datetime.date, win_end: datetime.date):
    start = ev["start"]
    all_day = ev["all_day"]
    dur = ev["duration"]
    rrule = ev.get("rrule")
    exdates: set[datetime.date] = ev.get("exdates", set())

    if not rrule:
        start_d = start if all_day else start.date()
        end_d = (start + dur - datetime.timedelta(days=1)) if all_day else (start + dur).date()
        if start_d <= win_end and end_d >= win_start:
            yield start, start + dur
        return

    freq = rrule.get("FREQ", "")
    interval = max(1, int(rrule.get("INTERVAL", "1") or "1"))
    count_limit = int(rrule["COUNT"]) if rrule.get("COUNT", "").isdigit() else 500
    until_date = None
    if "UNTIL" in rrule:
        try:
            u_val, u_all = parse_ics_dt(rrule["UNTIL"], {})
            until_date = u_val if u_all else u_val.date()
        except Exception:
            until_date = None

    byday = [WEEKDAY_MAP[d[-2:]] for d in rrule.get("BYDAY", "").split(",") if d[-2:] in WEEKDAY_MAP]
    emitted = 0
    cursor = start
    step = 0

    while emitted < count_limit and step < 1500:
        step += 1
        cand_dates = []
        if freq == "WEEKLY" and byday:
            cur_d = cursor if all_day else cursor.date()
            week_mon = cur_d - datetime.timedelta(days=cur_d.weekday())
            for wd in sorted(byday):
                d = week_mon + datetime.timedelta(days=wd)
                if d >= (start if all_day else start.date()):
                    cand = d if all_day else datetime.datetime.combine(d, cursor.timetz())
                    cand_dates.append(cand)
        else:
            cand_dates = [cursor]

        for occ in cand_dates:
            if emitted >= count_limit:
                break
            occ_d = occ if all_day else occ.date()
            if until_date and occ_d > until_date:
                return
            if occ_d > win_end:
                return
            emitted += 1
            if occ_d in exdates:
                continue
            occ_end = occ + dur
            end_d = (occ_end - datetime.timedelta(days=1)) if all_day else occ_end.date()
            if end_d >= win_start:
                yield occ, occ_end

        if freq == "DAILY":
            cursor = cursor + datetime.timedelta(days=interval)
        elif freq == "WEEKLY":
            cursor = cursor + datetime.timedelta(weeks=interval)
        elif freq == "MONTHLY":
            cursor = add_months(cursor, interval)
        elif freq == "YEARLY":
            cursor = add_months(cursor, 12 * interval)
        else:
            break


def parse_events_from_ics(raw: str, win_start: datetime.date, win_end: datetime.date) -> list[dict]:
    vevents: list[dict] = []
    cur: dict | None = None

    for line in unfold_ics(raw):
        upper = line.strip().upper()
        if upper == "BEGIN:VEVENT":
            cur = {"exdates": set(), "summary": "", "location": "", "description": "", "url": "", "uid": ""}
            continue
        if upper == "END:VEVENT":
            if cur and "start" in cur:
                vevents.append(cur)
            cur = None
            continue
        if cur is None:
            continue

        parsed = parse_prop(line)
        if not parsed:
            continue
        name, params, val = parsed

        if name == "UID":
            cur["uid"] = val.strip()
        elif name == "STATUS":
            cur["status"] = val.strip().upper()
        elif name == "SUMMARY":
            cur["summary"] = unescape_text(val)
        elif name == "LOCATION":
            cur["location"] = unescape_text(val)
        elif name == "DESCRIPTION":
            cur["description"] = unescape_text(val)
        elif name in ("URL", "X-GOOGLE-CONFERENCE"):
            cur["url"] = val.strip()
        elif name == "DTSTART":
            try:
                dt, all_day = parse_ics_dt(val, params)
                cur["start"] = dt
                cur["all_day"] = all_day
            except Exception:
                pass
        elif name == "DTEND":
            try:
                dt, _ = parse_ics_dt(val, params)
                cur["end"] = dt
            except Exception:
                pass
        elif name == "RRULE":
            cur["rrule"] = parse_rrule(val)
        elif name == "EXDATE":
            for part in val.split(","):
                try:
                    dt, ad = parse_ics_dt(part, params)
                    cur["exdates"].add(dt if ad else dt.date())
                except Exception:
                    pass
        elif name == "RECURRENCE-ID":
            try:
                dt, ad = parse_ics_dt(val, params)
                cur["recurrence_date"] = dt if ad else dt.date()
            except Exception:
                pass

    overrides: dict[str, set[datetime.date]] = {}
    for ev in vevents:
        if "recurrence_date" in ev and ev["uid"]:
            overrides.setdefault(ev["uid"], set()).add(ev["recurrence_date"])

    results: list[dict] = []
    for ev in vevents:
        if ev.get("status") == "CANCELLED":
            continue
        all_day = ev.get("all_day", False)
        start = ev["start"]
        if "end" in ev:
            dur = ev["end"] - start
        else:
            dur = datetime.timedelta(days=1 if all_day else 0, hours=0 if all_day else 1)
        if dur.total_seconds() < 0:
            dur = datetime.timedelta(days=1 if all_day else 0)
        ev["duration"] = dur
        if ev.get("rrule") and ev["uid"] in overrides:
            ev["exdates"] = ev.get("exdates", set()) | overrides[ev["uid"]]

        link = ev["url"]
        if not link:
            m = URL_RE.search(ev["location"] + " " + ev["description"])
            if m:
                link = m.group(0)

        for occ_start, occ_end in expand_occurrences(ev, win_start, win_end):
            if all_day:
                day_count = max(1, (occ_end - occ_start).days)
                for offset in range(min(day_count, 30)):
                    d = occ_start + datetime.timedelta(days=offset)
                    if win_start <= d <= win_end:
                        results.append({
                            "date": d.isoformat(),
                            "sortKey": f"{d.isoformat()}T00:00",
                            "startTime": "All day",
                            "endTime": "",
                            "allDay": True,
                            "summary": ev["summary"] or "(No title)",
                            "location": ev["location"],
                            "link": link,
                        })
            else:
                d = occ_start.date()
                if win_start <= d <= win_end:
                    results.append({
                        "date": d.isoformat(),
                        "sortKey": occ_start.strftime("%Y-%m-%dT%H:%M"),
                        "startTime": occ_start.strftime("%H:%M"),
                        "endTime": occ_end.strftime("%H:%M"),
                        "allDay": False,
                        "summary": ev["summary"] or "(No title)",
                        "location": ev["location"],
                        "link": link,
                    })

    return results


def fetch_url(url: str) -> str:
    clean = url.strip()
    if clean.startswith("webcal://"):
        clean = "https://" + clean[len("webcal://") :]
    if clean.startswith("file://"):
        with open(clean[len("file://") :], "r", encoding="utf-8", errors="replace") as f:
            return f.read()
    req = urllib.request.Request(clean, headers={"User-Agent": "CustomNotch-Calendar/1.0"})
    with urllib.request.urlopen(req, timeout=12) as resp:
        return resp.read().decode("utf-8", errors="replace")


def main() -> int:
    raw_urls = sys.argv[1] if len(sys.argv) > 1 else ""
    urls = [u.strip() for u in re.split(r"[\n,]+", raw_urls) if u.strip()]
    if not urls:
        print(json.dumps({"ok": True, "updated": "", "events": [], "error": ""}))
        return 0

    today = datetime.date.today()
    win_start = today - datetime.timedelta(days=40)
    win_end = today + datetime.timedelta(days=130)

    all_events: list[dict] = []
    errors: list[str] = []

    for u in urls:
        try:
            text = fetch_url(u)
            if "BEGIN:VCALENDAR" not in text:
                errors.append("URL did not return an iCal (.ics) feed")
                continue
            all_events.extend(parse_events_from_ics(text, win_start, win_end))
        except urllib.error.HTTPError as e:
            errors.append(f"HTTP {e.code} fetching calendar")
        except Exception as e:
            errors.append(str(e))

    all_events.sort(key=lambda e: (e["date"], not e["allDay"], e["sortKey"], e["summary"]))
    now_str = datetime.datetime.now().strftime("%H:%M")

    if errors and not all_events:
        print(json.dumps({"ok": False, "updated": now_str, "events": [], "error": errors[0]}))
        return 0

    print(json.dumps({
        "ok": len(errors) == 0,
        "updated": now_str,
        "events": all_events,
        "error": errors[0] if errors else "",
    }))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
