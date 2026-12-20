#include "CustomNotchDataLogic.h"

#include <algorithm>
#include <QCollator>
#include <QMetaType>
#include <QLocale>
#include <QRegularExpression>
#include <QString>
#include <QStringList>
#include <QVariant>

#include <cmath>

namespace {

bool isTruthy(const QVariant &value)
{
    if (!value.isValid() || value.isNull()) {
        return false;
    }

    switch (value.metaType().id()) {
    case QMetaType::Bool:
        return value.toBool();
    case QMetaType::Char:
    case QMetaType::Int:
    case QMetaType::LongLong:
    case QMetaType::Short:
    case QMetaType::SChar:
    case QMetaType::UInt:
    case QMetaType::ULongLong:
    case QMetaType::UShort:
        return value.toLongLong() != 0;
    case QMetaType::Double:
    case QMetaType::Float:
        return value.toDouble() != 0.0;
    case QMetaType::QString:
        return !value.toString().isEmpty();
    default:
        return true;
    }
}

bool matches(const QString &text, const QRegularExpression &pattern)
{
    return pattern.match(text).hasMatch();
}

} // namespace

QVariantList CustomNotchDataLogic::sortAndCapClipboard(const QVariantList &items) const
{
    QVariantList pinned;
    QVariantList unpinned;

    for (const QVariant &item : items) {
        const bool isPinned = isTruthy(item.toMap().value(QStringLiteral("pinned")));
        (isPinned ? pinned : unpinned).append(item);
    }

    pinned.append(unpinned);
    if (pinned.size() > 40) {
        pinned = pinned.mid(0, 40);
    }
    return pinned;
}

QVariantList CustomNotchDataLogic::recordClipboard(const QVariantList &history,
                                                   const QString &text,
                                                   const QString &timeText) const
{
    bool wasPinned = false;
    QVariantList rest;
    rest.reserve(history.size());

    for (const QVariant &item : history) {
        const QVariantMap entry = item.toMap();
        if (entry.value(QStringLiteral("text")).toString() == text) {
            wasPinned = isTruthy(entry.value(QStringLiteral("pinned")));
        } else {
            rest.append(item);
        }
    }

    rest.prepend(QVariantMap{
        {QStringLiteral("text"), text},
        {QStringLiteral("timeStr"), timeText},
        {QStringLiteral("pinned"), wasPinned}
    });
    return sortAndCapClipboard(rest);
}

QVariantList CustomNotchDataLogic::togglePinnedClipboard(const QVariantList &history,
                                                         const QString &text) const
{
    QVariantList updated;
    updated.reserve(history.size());

    for (const QVariant &item : history) {
        const QVariantMap entry = item.toMap();
        if (entry.value(QStringLiteral("text")).toString() == text) {
            updated.append(QVariantMap{
                {QStringLiteral("text"), entry.value(QStringLiteral("text"))},
                {QStringLiteral("timeStr"), entry.value(QStringLiteral("timeStr"))},
                {QStringLiteral("pinned"), !isTruthy(entry.value(QStringLiteral("pinned")))}
            });
        } else {
            updated.append(item);
        }
    }

    return sortAndCapClipboard(updated);
}

QVariantList CustomNotchDataLogic::removeClipboardItem(const QVariantList &history,
                                                        const QString &text) const
{
    QVariantList updated;
    updated.reserve(history.size());

    for (const QVariant &item : history) {
        if (item.toMap().value(QStringLiteral("text")).toString() != text) {
            updated.append(item);
        }
    }
    return updated;
}

QVariantList CustomNotchDataLogic::clearUnpinnedClipboard(const QVariantList &history) const
{
    QVariantList pinned;
    for (const QVariant &item : history) {
        if (isTruthy(item.toMap().value(QStringLiteral("pinned")))) {
            pinned.append(item);
        }
    }
    return pinned;
}

QVariantList CustomNotchDataLogic::filterApps(const QVariantList &records,
                                               const QString &query) const
{
    struct AppRecord {
        QVariant entry;
        QString name;
        QString genericName;
        QString comment;
        QString id;
        QString keywords;
    };

    QList<AppRecord> apps;
    apps.reserve(records.size());
    for (const QVariant &recordValue : records) {
        const QVariantMap record = recordValue.toMap();
        const QString name = record.value(QStringLiteral("name")).toString();
        if (isTruthy(record.value(QStringLiteral("noDisplay"))) || name.isEmpty()) {
            continue;
        }

        apps.append({
            record.value(QStringLiteral("entry")),
            name,
            record.value(QStringLiteral("genericName")).toString(),
            record.value(QStringLiteral("comment")).toString(),
            record.value(QStringLiteral("id")).toString(),
            record.value(QStringLiteral("keywords")).toString()
        });
    }

    QCollator collator;
    std::stable_sort(apps.begin(), apps.end(), [&collator](const AppRecord &left, const AppRecord &right) {
        return collator.compare(left.name, right.name) < 0;
    });

    const QString search = query.trimmed().toLower();
    QVariantList prefixMatches;
    QVariantList otherMatches;
    for (const AppRecord &app : apps) {
        if (search.isEmpty()) {
            prefixMatches.append(app.entry);
            continue;
        }

        const QString name = app.name.toLower();
        const bool prefix = name.startsWith(search);
        const bool match = prefix
            || name.contains(search)
            || app.genericName.toLower().contains(search)
            || app.comment.toLower().contains(search)
            || app.id.toLower().contains(search)
            || app.keywords.toLower().contains(search);
        if (prefix) {
            prefixMatches.append(app.entry);
        } else if (match) {
            otherMatches.append(app.entry);
        }
    }

    prefixMatches.append(otherMatches);
    return prefixMatches;
}

QVariantMap CustomNotchDataLogic::indexCalendarEvents(const QVariantList &events) const
{
    QVariantMap index;

    for (const QVariant &value : events) {
        const QVariantMap event = value.toMap();
        const QVariant dateValue = event.value(QStringLiteral("date"));
        if (!isTruthy(dateValue)) {
            continue;
        }

        const QString date = dateValue.toString();
        QVariantList dayEvents = index.value(date).toList();
        dayEvents.append(value);
        index.insert(date, dayEvents);
    }

    return index;
}

QString CustomNotchDataLogic::calendarDateKey(int year, int monthZeroBased, int day) const
{
    const QDate date(year, monthZeroBased + 1, day);
    return date.isValid() ? date.toString(Qt::ISODate) : QString();
}

QString CustomNotchDataLogic::calendarMonthLabel(int year, int monthZeroBased) const
{
    const QDate firstDay(year, monthZeroBased + 1, 1);
    return firstDay.isValid()
        ? QLocale().toString(firstDay, QStringLiteral("MMMM yyyy"))
        : QString();
}

QVariantList CustomNotchDataLogic::calendarGridCells(int year, int monthZeroBased,
                                                      const QString &todayKey) const
{
    const QDate firstDay(year, monthZeroBased + 1, 1);
    if (!firstDay.isValid()) {
        return {};
    }

    const int firstSundayBasedDay = firstDay.dayOfWeek() % 7;
    QVariantList cells;
    cells.reserve(42);

    for (int i = 0; i < 42; ++i) {
        const QDate date = firstDay.addDays(i - firstSundayBasedDay);
        const QString key = date.toString(Qt::ISODate);
        cells.append(QVariantMap{
            {QStringLiteral("day"), date.day()},
            {QStringLiteral("key"), key},
            {QStringLiteral("inMonth"), date.month() == firstDay.month()},
            {QStringLiteral("isToday"), key == todayKey}
        });
    }

    return cells;
}

QString CustomNotchDataLogic::selectedDayLabel(const QString &dateKey,
                                                const QString &todayKey) const
{
    const QDate date = QDate::fromString(dateKey, Qt::ISODate);
    if (!date.isValid()) {
        return dateKey;
    }

    const QString label = QLocale().toString(date, QStringLiteral("ddd d MMM"));
    return dateKey == todayKey
        ? QStringLiteral("Today \u00b7 %1").arg(label)
        : label;
}

int CustomNotchDataLogic::parseMinutes(const QVariant &time) const
{
    if (time.metaType().id() != QMetaType::QString) {
        return -1;
    }

    static const QRegularExpression pattern(QStringLiteral("^([0-9]{1,2}):([0-9]{2})$"));
    const QRegularExpressionMatch match = pattern.match(time.toString());
    if (!match.hasMatch()) {
        return -1;
    }

    return match.captured(1).toInt() * 60 + match.captured(2).toInt();
}

int CustomNotchDataLogic::eventEndMinutes(const QVariantMap &event, bool clampToDay,
                                          int minimumDuration) const
{
    const int start = parseMinutes(event.value(QStringLiteral("startTime")));
    if (start < 0) {
        return -1;
    }

    const QVariant endTime = event.value(QStringLiteral("endTime"));
    const int rawEnd = isTruthy(endTime) ? parseMinutes(endTime) : -1;
    int end = rawEnd >= 0 ? (rawEnd <= start ? rawEnd + 1440 : rawEnd) : start + 45;
    if (minimumDuration > 0) {
        end = std::max(start + minimumDuration, end);
    }
    return clampToDay ? std::min(1440, end) : end;
}

QString CustomNotchDataLogic::formatSeconds(qreal seconds) const
{
    if (!std::isfinite(seconds)) {
        seconds = 0;
    }

    const qint64 wholeSeconds = std::max<qint64>(0, static_cast<qint64>(std::floor(seconds)));
    const qint64 minutes = wholeSeconds / 60;
    const qint64 remainder = wholeSeconds % 60;
    return QStringLiteral("%1:%2")
        .arg(minutes)
        .arg(remainder, 2, 10, QLatin1Char('0'));
}

QString CustomNotchDataLogic::wifiGlyph(bool enabled, bool hasSsid, int signal) const
{
    if (!enabled) {
        return QStringLiteral("wifi_off");
    }
    if (!hasSsid) {
        return QStringLiteral("wifi_find");
    }
    if (signal > 70) {
        return QStringLiteral("wifi");
    }
    if (signal > 35) {
        return QStringLiteral("wifi_2_bar");
    }
    return QStringLiteral("wifi_1_bar");
}

QString CustomNotchDataLogic::formatMinuteTime(int minutes) const
{
    const int clamped = std::max(0, minutes);
    const int hours = clamped / 60;
    const int minutePart = clamped % 60;
    const QString hourText = hours < 10
        ? QStringLiteral("0") + QString::number(hours)
        : QString::number(hours);
    const QString minuteText = minutePart < 10
        ? QStringLiteral("0") + QString::number(minutePart)
        : QString::number(minutePart);
    return QStringLiteral("%1:%2")
        .arg(hourText, minuteText);
}

QString CustomNotchDataLogic::formatDuration(int minutes) const
{
    const int clamped = std::max(0, minutes);
    const int hours = clamped / 60;
    const int minutePart = clamped % 60;
    if (hours > 0 && minutePart > 0) {
        return QStringLiteral("%1h %2m").arg(hours).arg(minutePart);
    }
    if (hours > 0) {
        return QStringLiteral("%1h").arg(hours);
    }
    return QStringLiteral("%1m").arg(minutePart);
}

QString CustomNotchDataLogic::eventCategoryColor(const QString &summary, bool lightTheme) const
{
    const QString text = summary.toLower();
    static const QRegularExpression workPattern(
        QStringLiteral("\\b(code|coding|dev|work|study|college|project|class|lab|lecture|hw|assignment)\\b"));
    static const QRegularExpression mealPattern(
        QStringLiteral("\\b(breakfast|lunch|dinner|meal|food|eat|fresh|coffee|tea|snack|break)\\b"));
    static const QRegularExpression healthPattern(
        QStringLiteral("\\b(gym|workout|walk|run|exercise|yoga|health|sleep|rest)\\b"));
    static const QRegularExpression meetingPattern(
        QStringLiteral("\\b(meet|meeting|call|sync|interview|exam|quiz|test|deadline)\\b"));
    static const QRegularExpression funPattern(
        QStringLiteral("\\b(holiday|trip|travel|party|birthday|celebration|movie|game|music)\\b"));
    static const QRegularExpression readingPattern(
        QStringLiteral("\\b(read|book|write|notes|journal|plan|review|task|todo)\\b"));

    if (matches(text, workPattern)) {
        return lightTheme ? QStringLiteral("#93C5FD") : QStringLiteral("#60A5FA");
    }
    if (matches(text, mealPattern)) {
        return lightTheme ? QStringLiteral("#FCD34D") : QStringLiteral("#FBBF24");
    }
    if (matches(text, healthPattern)) {
        return lightTheme ? QStringLiteral("#86EFAC") : QStringLiteral("#34D399");
    }
    if (matches(text, meetingPattern)) {
        return lightTheme ? QStringLiteral("#F9A8D4") : QStringLiteral("#F472B6");
    }
    if (matches(text, funPattern)) {
        return lightTheme ? QStringLiteral("#C4B5FD") : QStringLiteral("#A78BFA");
    }
    if (matches(text, readingPattern)) {
        return lightTheme ? QStringLiteral("#67E8F9") : QStringLiteral("#38BDF8");
    }

    static const QStringList lightPalette{
        QStringLiteral("#93C5FD"), QStringLiteral("#FCD34D"),
        QStringLiteral("#86EFAC"), QStringLiteral("#F9A8D4"),
        QStringLiteral("#C4B5FD"), QStringLiteral("#FDBA74"),
        QStringLiteral("#67E8F9"), QStringLiteral("#BEF264")
    };
    static const QStringList darkPalette{
        QStringLiteral("#74C69D"), QStringLiteral("#60A5FA"),
        QStringLiteral("#FBBF24"), QStringLiteral("#F472B6"),
        QStringLiteral("#A78BFA"), QStringLiteral("#34D399"),
        QStringLiteral("#FB923C"), QStringLiteral("#38BDF8")
    };

    quint32 hash = 0;
    for (const QChar character : text) {
        hash = hash * 31u + character.unicode();
    }
    const quint32 magnitude = (hash & 0x80000000u) ? 0u - hash : hash;
    const QStringList &palette = lightTheme ? lightPalette : darkPalette;
    return palette.at(static_cast<qsizetype>(magnitude % static_cast<quint32>(palette.size())));
}
