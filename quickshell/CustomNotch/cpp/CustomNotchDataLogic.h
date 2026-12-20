#pragma once

#include <QObject>
#include <QDate>
#include <QVariantList>
#include <QVariantMap>
#include <QString>

class CustomNotchDataLogic : public QObject
{
    Q_OBJECT

public:
    using QObject::QObject;

    Q_INVOKABLE QVariantList sortAndCapClipboard(const QVariantList &items) const;
    Q_INVOKABLE QVariantList recordClipboard(const QVariantList &history,
                                              const QString &text,
                                              const QString &timeText) const;
    Q_INVOKABLE QVariantList togglePinnedClipboard(const QVariantList &history,
                                                    const QString &text) const;
    Q_INVOKABLE QVariantList removeClipboardItem(const QVariantList &history,
                                                 const QString &text) const;
    Q_INVOKABLE QVariantList clearUnpinnedClipboard(const QVariantList &history) const;
    Q_INVOKABLE QVariantList filterApps(const QVariantList &records,
                                        const QString &query) const;
    Q_INVOKABLE QVariantMap indexCalendarEvents(const QVariantList &events) const;
    Q_INVOKABLE QString calendarDateKey(int year, int monthZeroBased, int day) const;
    Q_INVOKABLE QString calendarMonthLabel(int year, int monthZeroBased) const;
    Q_INVOKABLE QVariantList calendarGridCells(int year, int monthZeroBased,
                                               const QString &todayKey) const;
    Q_INVOKABLE QString selectedDayLabel(const QString &dateKey,
                                         const QString &todayKey) const;
    Q_INVOKABLE int parseMinutes(const QVariant &time) const;
    Q_INVOKABLE int eventEndMinutes(const QVariantMap &event, bool clampToDay,
                                    int minimumDuration) const;
    Q_INVOKABLE QString formatSeconds(qreal seconds) const;
    Q_INVOKABLE QString wifiGlyph(bool enabled, bool hasSsid, int signal) const;
    Q_INVOKABLE QString formatMinuteTime(int minutes) const;
    Q_INVOKABLE QString formatDuration(int minutes) const;
    Q_INVOKABLE QString eventCategoryColor(const QString &summary, bool lightTheme) const;
};
