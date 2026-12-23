// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "ringscore.h"

#include <QTest>

using namespace Qt::StringLiterals;

class GoingBackNewsTest : public QObject
{
    Q_OBJECT

private:
    const QDateTime m_went = QDateTime::fromSecsSinceEpoch(1'800'000'000);

    QVariantList ring(const QString &kind, qint64 secondsAfter) const
    {
        return {QVariantMap{{u"kind"_s, kind}, {u"time"_s, m_went.addSecs(secondsAfter)}}};
    }

private Q_SLOTS:
    void newsForADay()
    {
        QVERIFY(RingsCore::goingBackIsNews(m_went, m_went, {}));
        QVERIFY(RingsCore::goingBackIsNews(m_went, m_went.addSecs(24 * 3600), {}));
        QVERIFY(!RingsCore::goingBackIsNews(m_went, m_went.addSecs(24 * 3600 + 1), {}));
        QVERIFY(!RingsCore::goingBackIsNews(QDateTime(), m_went, {}));
    }

    void notAfterAnUpdate()
    {
        const QDateTime now = m_went.addSecs(3600);
        QVERIFY(!RingsCore::goingBackIsNews(m_went, now, ring(u"update"_s, 60)));
        QVERIFY(RingsCore::goingBackIsNews(m_went, now, ring(u"update"_s, -60)));
        QVERIFY(RingsCore::goingBackIsNews(m_went, now, ring(u"way-back"_s, 0)));
        QVERIFY(RingsCore::goingBackIsNews(m_went, now, ring(u"apps"_s, 60)));
        QVERIFY(RingsCore::goingBackIsNews(m_went, now, ring(u"manual"_s, 60)));
    }
};

QTEST_GUILESS_MAIN(GoingBackNewsTest)

#include "goingbacknewstest.moc"
