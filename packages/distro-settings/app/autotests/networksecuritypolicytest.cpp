// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <QQmlComponent>
#include <QQmlEngine>
#include <QMetaType>
#include <QTest>

class NetworkSecurityPolicyTest : public QObject
{
    Q_OBJECT
    QQmlEngine engine;
    QObject *policy = nullptr;

    QString kind(const QVariant &securityType)
    {
        QVariant result;
        if (!QMetaObject::invokeMethod(policy, "authenticationKind", Q_RETURN_ARG(QVariant, result),
                                       Q_ARG(QVariant, securityType))) {
            QTest::qFail("QMetaObject::invokeMethod(authenticationKind) failed", __FILE__, __LINE__);
            return {};
        }
        return result.toString();
    }

    bool requiresProfileEditor(const QVariant &authenticationKind)
    {
        QVariant result;
        if (!QMetaObject::invokeMethod(policy, "requiresProfileEditor", Q_RETURN_ARG(QVariant, result),
                                       Q_ARG(QVariant, authenticationKind))) {
            QTest::qFail("QMetaObject::invokeMethod(requiresProfileEditor) failed", __FILE__, __LINE__);
            return true;
        }
        if (result.metaType().id() != QMetaType::Bool) {
            QTest::qFail("requiresProfileEditor did not return a bool", __FILE__, __LINE__);
            return true;
        }
        return result.toBool();
    }

private Q_SLOTS:
    void initTestCase()
    {
        QQmlComponent component(&engine);
        component.setData("import QtQml\nimport \"NetworkSecurityPolicy.js\" as Policy\n"
                          "QtObject { function authenticationKind(value) { return Policy.authenticationKind(value, {"
                          "NoneSecurity: 0, StaticWep: 1, DynamicWep: 2, Leap: 3, WpaPsk: 4, WpaEap: 5, "
                          "Wpa2Psk: 6, Wpa2Eap: 7, SAE: 8, Wpa3SuiteB192: 9, OWE: 10, UnknownSecurity: 11}) } "
                          "function authenticationKindWithoutEnums(value) { return Policy.authenticationKind(value, undefined) } "
                          "function authenticationKindWithoutRoles(value) { return Policy.authenticationKind(value, {}) } "
                          "function requiresProfileEditor(value) { return Policy.requiresProfileEditor(value) } }",
                          QUrl::fromLocalFile(QStringLiteral(TARGET_JS)));
        policy = component.create();
        QVERIFY2(policy, qPrintable(component.errorString()));
    }

    void openAndEnhancedOpenAreDistinctPasswordFreeModes()
    {
        QCOMPARE(kind(QVariant(0)), QStringLiteral("open"));
        QCOMPARE(kind(QVariant(10)), QStringLiteral("enhanced-open"));
    }

    void personalNetworksRequireProfileEditor()
    {
        for (const int securityType : {1, 4, 6, 8})
            QCOMPARE(kind(QVariant(securityType)), QStringLiteral("personal"));
    }

    void enterpriseModesRequireAdvancedProfileSetup()
    {
        for (const int securityType : {2, 3, 5, 7, 9})
            QCOMPARE(kind(QVariant(securityType)), QStringLiteral("enterprise"));
    }

    void unknownAndFutureSecurityModesFailClosed()
    {
        QCOMPARE(kind(QVariant(11)), QStringLiteral("unsupported"));
        QCOMPARE(kind(QVariant(12)), QStringLiteral("unsupported"));
        QCOMPARE(kind(QVariant(-1)), QStringLiteral("unsupported"));
    }

    void missingMalformedAndUnrecognizedSecurityValuesFailClosed()
    {
        const QString missingValue = kind(QVariant());
        const QString malformedNumber = kind(QVariant(QStringLiteral("4")));
        const QString malformedName = kind(QVariant(QStringLiteral("open")));
        const QString unrecognizedValue = kind(QVariant(13));
        QCOMPARE(missingValue, QStringLiteral("unsupported"));
        QCOMPARE(malformedNumber, QStringLiteral("unsupported"));
        QCOMPARE(malformedName, QStringLiteral("unsupported"));
        QCOMPARE(unrecognizedValue, QStringLiteral("unsupported"));
        QVERIFY(requiresProfileEditor(missingValue));
        QVERIFY(requiresProfileEditor(malformedNumber));
        QVERIFY(requiresProfileEditor(malformedName));
        QVERIFY(requiresProfileEditor(unrecognizedValue));

        QVariant result;
        QVERIFY(QMetaObject::invokeMethod(policy, "authenticationKindWithoutEnums", Q_RETURN_ARG(QVariant, result),
                                          Q_ARG(QVariant, QVariant(0))));
        QCOMPARE(result.toString(), QStringLiteral("unsupported"));
        QVERIFY(QMetaObject::invokeMethod(policy, "authenticationKindWithoutRoles", Q_RETURN_ARG(QVariant, result),
                                          Q_ARG(QVariant, QVariant(0))));
        QCOMPARE(result.toString(), QStringLiteral("unsupported"));
    }

    void onlyPasswordFreeModesCanUseQuickConnect()
    {
        QVERIFY(!requiresProfileEditor(QStringLiteral("open")));
        QVERIFY(!requiresProfileEditor(QStringLiteral("enhanced-open")));
        for (const QString &value : {QStringLiteral("personal"), QStringLiteral("enterprise"), QStringLiteral("unsupported"), QString()})
            QVERIFY(requiresProfileEditor(value));
        QVERIFY(requiresProfileEditor(QVariant()));
        QVERIFY(requiresProfileEditor(QVariant(QStringLiteral("open "))));
    }
};

QTEST_GUILESS_MAIN(NetworkSecurityPolicyTest)
#include "networksecuritypolicytest.moc"
