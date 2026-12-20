#pragma once

#include <QObject>
#include <QString>

class LockNotchState : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool hovered READ hovered WRITE setHovered NOTIFY hoveredChanged)
    Q_PROPERTY(bool hasPassword READ hasPassword WRITE setHasPassword NOTIFY hasPasswordChanged)
    Q_PROPERTY(bool authenticating READ authenticating WRITE setAuthenticating NOTIFY authenticatingChanged)
    Q_PROPERTY(QString errorText READ errorText WRITE setErrorText NOTIFY errorTextChanged)
    Q_PROPERTY(bool expanded READ expanded NOTIFY expandedChanged)

public:
    explicit LockNotchState(QObject *parent = nullptr);

    bool hovered() const;
    void setHovered(bool hovered);

    bool hasPassword() const;
    void setHasPassword(bool hasPassword);

    bool authenticating() const;
    void setAuthenticating(bool authenticating);

    QString errorText() const;
    void setErrorText(const QString &errorText);

    bool expanded() const;

signals:
    void hoveredChanged();
    void hasPasswordChanged();
    void authenticatingChanged();
    void errorTextChanged();
    void expandedChanged();

private:
    bool hovered_ = false;
    bool hasPassword_ = false;
    bool authenticating_ = false;
    QString errorText_;
};
