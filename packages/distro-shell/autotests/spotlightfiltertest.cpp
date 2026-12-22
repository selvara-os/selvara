/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "spotlightfilter.h"

#include <KRunner/AbstractRunner>
#include <KRunner/QueryMatch>
#include <KRunner/ResultsModel>

#include <QAbstractListModel>
#include <QJsonObject>
#include <QPointer>
#include <QTest>
#include <QUrl>

using namespace Qt::StringLiterals;

namespace
{
class FakeRunner : public KRunner::AbstractRunner
{
public:
    explicit FakeRunner(const QString &id, QObject *parent)
        : KRunner::AbstractRunner(parent, KPluginMetaData(QJsonObject{{u"KPlugin"_s, QJsonObject{{u"Id"_s, id}, {u"Name"_s, id}}}}, QString()))
    {
    }
    void match(KRunner::RunnerContext &) override
    {
    }
};

// What KRunner's ResultsModel gives the filter: a row with a runner and a
// title; the query is a property of the model.
class FakeResults : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QString queryString MEMBER m_query)

public:
    struct Row {
        QString runner;
        QString title;
    };

    explicit FakeResults(QObject *parent = nullptr)
        : QAbstractListModel(parent)
    {
    }

    void setRows(const QString &query, const QList<Row> &rows)
    {
        beginResetModel();
        m_query = query;
        m_rows = rows;
        m_runners.clear();
        endResetModel();
    }

    int rowCount(const QModelIndex &parent = {}) const override
    {
        return parent.isValid() ? 0 : m_rows.size();
    }

    QHash<int, QByteArray> roleNames() const override
    {
        return {{Qt::DisplayRole, "display"},
                {KRunner::ResultsModel::UrlsRole, "urls"},
                {KRunner::ResultsModel::QueryMatchRole, "queryMatch"},
                {KRunner::ResultsModel::CategoryRole, "category"}};
    }

    QVariant data(const QModelIndex &index, int role) const override
    {
        const Row &row = m_rows.at(index.row());
        switch (role) {
        case Qt::DisplayRole:
            return row.title;
        case KRunner::ResultsModel::CategoryRole:
            return row.runner;
        case KRunner::ResultsModel::UrlsRole:
            return QVariant::fromValue(QList<QUrl>());
        case KRunner::ResultsModel::QueryMatchRole: {
            auto &runner = m_runners[row.runner];
            if (!runner) {
                runner = new FakeRunner(row.runner, const_cast<FakeResults *>(this));
            }
            KRunner::QueryMatch match(runner);
            match.setText(row.title);
            return QVariant::fromValue(match);
        }
        }
        return {};
    }

private:
    QString m_query;
    QList<Row> m_rows;
    mutable QHash<QString, QPointer<FakeRunner>> m_runners;
};

QStringList titles(const QAbstractItemModel &model)
{
    QStringList list;
    for (int row = 0; row < model.rowCount(); ++row) {
        list << model.index(row, 0).data(Qt::DisplayRole).toString();
    }
    return list;
}
}

// What Search lists and in which order (ADR-0437).
class SpotlightFilterTest : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void looksLikeCommand_data()
    {
        QTest::addColumn<QString>("typed");
        QTest::addColumn<bool>("command");
        QTest::newRow("plain word") << u"wall"_s << false;
        QTest::newRow("another word") << u"set"_s << false;
        QTest::newRow("empty") << QString() << false;
        QTest::newRow("two words") << u"ls -la"_s << true;
        QTest::newRow("a path") << u"/usr/bin/env"_s << true;
        QTest::newRow("home") << u"~/bin/run"_s << true;
        QTest::newRow("here") << u"./build"_s << true;
        QTest::newRow("a pipe") << u"dmesg|tail"_s << true;
    }
    void looksLikeCommand()
    {
        QFETCH(QString, typed);
        QFETCH(bool, command);
        QCOMPARE(SpotlightFilter::looksLikeCommand(typed), command);
    }

    // "wall" is also a program that writes to every terminal: it is not
    // offered as the thing to run for a word.
    void aPlainWordIsNotACommand()
    {
        FakeResults source;
        SpotlightFilter filter;
        filter.setSourceModel(&source);
        source.setRows(u"wall"_s, {{u"krunner_shell"_s, u"Run wall"_s}, {u"krunner_selvara_settings"_s, u"Wallpaper"_s}});
        QCOMPARE(titles(filter), (QStringList{u"Wallpaper"_s}));
    }

    void aProgramNameOffersToRunIt()
    {
        QVERIFY(SpotlightFilter::offersCommand(u"echo"_s));
        QVERIFY(!SpotlightFilter::offersCommand(u"reboot"_s));
        QVERIFY(!SpotlightFilter::offersCommand(u"nosuchprogramhere"_s));
        QVERIFY(!SpotlightFilter::offersCommand(u"e"_s));
    }

    void aCommandComesLast()
    {
        FakeResults source;
        SpotlightFilter filter;
        filter.setSourceModel(&source);
        source.setRows(u"ls -la"_s, {{u"krunner_shell"_s, u"Run ls -la"_s}, {u"krunner_appstream"_s, u"ls -la tool"_s}, {u"baloosearch"_s, u"ls-la.txt"_s}});
        filter.sort(0);
        QCOMPARE(titles(filter), (QStringList{u"ls-la.txt"_s, u"ls -la tool"_s, u"Run ls -la"_s}));
    }

    void onlyOurSettingsPages()
    {
        FakeResults source;
        SpotlightFilter filter;
        filter.setSourceModel(&source);
        source.setRows(u"night"_s, {{u"krunner_systemsettings"_s, u"Night Light (KDE)"_s}, {u"krunner_selvara_settings"_s, u"Night Light"_s}});
        QCOMPARE(titles(filter), (QStringList{u"Night Light"_s}));
    }
};

QTEST_GUILESS_MAIN(SpotlightFilterTest)

#include "spotlightfiltertest.moc"
