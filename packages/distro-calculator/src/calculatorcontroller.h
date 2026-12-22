/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#pragma once

#include <QObject>
#include <QVariantList>

class CalculatorController final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString mode READ mode NOTIFY changed)
    Q_PROPERTY(QString expression READ expression WRITE setExpression NOTIFY changed)
    Q_PROPERTY(QString answer READ answer NOTIFY changed)
    Q_PROPERTY(QString previewValue READ previewValue NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QString angleUnit READ angleUnit NOTIFY changed)
    Q_PROPERTY(int base READ base NOTIFY changed)
    Q_PROPERTY(QString memory READ memory NOTIFY changed)
    Q_PROPERTY(QVariantList history READ history NOTIFY changed)

public:
    explicit CalculatorController(QObject *parent = nullptr);

    QString mode() const;
    QString expression() const;
    QString answer() const;
    QString previewValue() const;
    QString error() const;
    QString angleUnit() const;
    int base() const;
    QString memory() const;
    QVariantList history() const;

    void setExpression(const QString &expression);

    Q_INVOKABLE void append(const QString &text);
    Q_INVOKABLE void clear();
    Q_INVOKABLE void backspace();
    Q_INVOKABLE void calculate();
    Q_INVOKABLE void setMode(const QString &mode);
    Q_INVOKABLE void setAngleUnit(const QString &unit);
    Q_INVOKABLE void setBase(int base);
    Q_INVOKABLE void copyResult() const;
    Q_INVOKABLE void copyText(const QString &text) const;
    Q_INVOKABLE void selectHistory(int index);
    Q_INVOKABLE void clearHistory();
    Q_INVOKABLE bool bitIsSet(int bit) const;
    Q_INVOKABLE void toggleBit(int bit);
    Q_INVOKABLE void memoryClear();
    Q_INVOKABLE void memoryRecall();
    Q_INVOKABLE void memoryStore();
    Q_INVOKABLE void memoryAdd();
    Q_INVOKABLE void setupTestView(const QString &view);

Q_SIGNALS:
    void changed();

private:
    void updatePreview();
    void pushHistory(const QString &expression, const QString &answer);
    bool degrees() const;

    QString m_mode = QStringLiteral("Basic");
    QString m_expression;
    QString m_answer = QStringLiteral("0");
    QString m_previewValue;
    QString m_error;
    QString m_angleUnit = QStringLiteral("Degrees");
    QString m_memory;
    int m_base = 10;
    bool m_justCalculated = false;
    QVariantList m_history;
};
