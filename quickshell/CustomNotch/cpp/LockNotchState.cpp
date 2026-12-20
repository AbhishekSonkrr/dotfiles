#include "LockNotchState.h"

LockNotchState::LockNotchState(QObject *parent)
    : QObject(parent)
{
}

bool LockNotchState::hovered() const
{
    return hovered_;
}

void LockNotchState::setHovered(bool hovered)
{
    if (hovered_ == hovered) {
        return;
    }

    const bool wasExpanded = expanded();
    hovered_ = hovered;
    emit hoveredChanged();
    if (wasExpanded != expanded()) {
        emit expandedChanged();
    }
}

bool LockNotchState::hasPassword() const
{
    return hasPassword_;
}

void LockNotchState::setHasPassword(bool hasPassword)
{
    if (hasPassword_ == hasPassword) {
        return;
    }

    const bool wasExpanded = expanded();
    hasPassword_ = hasPassword;
    emit hasPasswordChanged();
    if (wasExpanded != expanded()) {
        emit expandedChanged();
    }
}

bool LockNotchState::authenticating() const
{
    return authenticating_;
}

void LockNotchState::setAuthenticating(bool authenticating)
{
    if (authenticating_ == authenticating) {
        return;
    }

    const bool wasExpanded = expanded();
    authenticating_ = authenticating;
    emit authenticatingChanged();
    if (wasExpanded != expanded()) {
        emit expandedChanged();
    }
}

QString LockNotchState::errorText() const
{
    return errorText_;
}

void LockNotchState::setErrorText(const QString &errorText)
{
    if (errorText_ == errorText) {
        return;
    }

    const bool wasExpanded = expanded();
    errorText_ = errorText;
    emit errorTextChanged();
    if (wasExpanded != expanded()) {
        emit expandedChanged();
    }
}

bool LockNotchState::expanded() const
{
    return hovered_ || hasPassword_ || authenticating_ || !errorText_.isEmpty();
}
