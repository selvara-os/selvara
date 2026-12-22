// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include <KConfigGroup>
#include <KPluginFactory>
#include <KQuickConfigModule>
#include <KSharedConfig>
#include <KWallet>

#include <QHostAddress>
#include <QUrl>

#include <functional>
#include <vector>

using namespace Qt::StringLiterals;

namespace
{
const QString walletFolder = u"@DISTRO_ID@"_s;
const QString walletKey = u"spotlight-ask"_s;
}

// Settings > Desktop & Dock > Spotlight (docs/brief.md 3.2 and 5.4, ADR-0156):
// Ask mode is off until the user stores an API key here and turns it on.
// The key goes to KWallet (folder @DISTRO_ID@, entry spotlight-ask); the
// rest to @DISTRO_ID@rc [SpotlightAsk], which the shell watches.
class AskModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(bool askEnabled READ askEnabled WRITE setAskEnabled NOTIFY changed)
    // "anthropic", "openai" or "gemini" request format.
    Q_PROPERTY(QString format READ format WRITE setFormat NOTIFY changed)
    Q_PROPERTY(QString baseUrl READ baseUrl WRITE setBaseUrl NOTIFY changed)
    Q_PROPERTY(bool localEndpoint READ localEndpoint NOTIFY changed)
    Q_PROPERTY(QString model READ model WRITE setModel NOTIFY changed)
    Q_PROPERTY(bool hasKey READ hasKey NOTIFY changed)
    Q_PROPERTY(bool walletBusy READ walletBusy NOTIFY changed)
    Q_PROPERTY(bool walletFailed READ walletFailed NOTIFY changed)

public:
    AskModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_group(KSharedConfig::openConfig(u"@DISTRO_ID@rc"_s), u"SpotlightAsk"_s)
    {
        setButtons(NoAdditionalButton);
        // Whether a key is stored is remembered here, so opening this page
        // never opens (or creates) the wallet; only Store and Remove do.
        m_hasKey = m_group.readEntry("KeyStored", false);
    }

    ~AskModule() override
    {
        delete m_wallet;
    }

    bool askEnabled() const
    {
        return m_group.readEntry("Enabled", false);
    }
    void setAskEnabled(bool enabled)
    {
        write("Enabled", enabled && (m_hasKey || localEndpoint()));
    }
    QString format() const
    {
        return m_group.readEntry("Format", u"anthropic"_s);
    }
    void setFormat(const QString &format)
    {
        const QString selected = format == u"openai"_s || format == u"gemini"_s || format == u"deepseek"_s ? format : u"anthropic"_s;
        if (selected == u"gemini"_s) {
            const QString currentUrl = baseUrl();
            if (currentUrl == u"https://api.anthropic.com"_s || currentUrl == u"https://api.openai.com/v1"_s
                || currentUrl == u"https://api.deepseek.com"_s) {
                write("BaseUrl", u"https://generativelanguage.googleapis.com"_s);
            }
            const QString currentModel = model();
            if (currentModel.isEmpty() || currentModel.startsWith(u"claude-"_s) || currentModel.startsWith(u"gpt-"_s)
                || currentModel.startsWith(u"deepseek-"_s)) {
                write("Model", u"gemini-3.8-flash"_s);
            }
        } else if (selected == u"deepseek"_s) {
            const QString currentUrl = baseUrl();
            if (currentUrl == u"https://api.anthropic.com"_s || currentUrl == u"https://api.openai.com/v1"_s
                || currentUrl == u"https://generativelanguage.googleapis.com"_s) {
                write("BaseUrl", u"https://api.deepseek.com"_s);
            }
            const QString currentModel = model();
            if (currentModel.isEmpty() || currentModel.startsWith(u"claude-"_s) || currentModel.startsWith(u"gpt-"_s)
                || currentModel.startsWith(u"gemini-"_s)) {
                write("Model", u"deepseek-flash"_s);
            }
        }
        write("Format", selected);
    }
    QString baseUrl() const
    {
        return m_group.readEntry("BaseUrl", u"https://api.anthropic.com"_s);
    }
    void setBaseUrl(const QString &url)
    {
        write("BaseUrl", url.trimmed());
        if (!m_hasKey && !localEndpoint()) {
            write("Enabled", false);
        }
    }
    bool localEndpoint() const
    {
        const QUrl url(baseUrl(), QUrl::StrictMode);
        if (!url.isValid() || (url.scheme() != u"http"_s && url.scheme() != u"https"_s)) {
            return false;
        }
        const QString host = url.host();
        if (host.compare(u"localhost"_s, Qt::CaseInsensitive) == 0) {
            return true;
        }
        QHostAddress address;
        return address.setAddress(host) && address.isLoopback();
    }
    QString model() const
    {
        return m_group.readEntry("Model", u"claude-opus-5-5"_s);
    }
    void setModel(const QString &model)
    {
        write("Model", model.trimmed());
    }
    bool hasKey() const
    {
        return m_hasKey;
    }
    bool walletBusy() const
    {
        return !m_pending.empty();
    }
    bool walletFailed() const
    {
        return m_walletFailed;
    }

    Q_INVOKABLE void storeKey(const QString &key)
    {
        if (key.trimmed().isEmpty()) {
            return;
        }
        withWallet([this, key] {
            if (!m_wallet->hasFolder(walletFolder)) {
                m_wallet->createFolder(walletFolder);
            }
            m_hasKey = m_wallet->setFolder(walletFolder) && m_wallet->writePassword(walletKey, key.trimmed()) == 0;
            write("KeyStored", m_hasKey);
        });
    }

    Q_INVOKABLE void removeKey()
    {
        withWallet([this] {
            if (m_wallet->setFolder(walletFolder)) {
                m_wallet->removeEntry(walletKey);
            }
            m_hasKey = false;
            write("KeyStored", false);
            setAskEnabled(false);
        });
    }

Q_SIGNALS:
    void changed();

private:
    // Runs an action once the wallet is open; the wallet may ask the user to
    // unlock it, so it opens without blocking the page.
    void withWallet(std::function<void()> action)
    {
        m_pending.push_back(std::move(action));
        Q_EMIT changed();
        if (m_wallet && m_wallet->isOpen()) {
            runPending(true);
            return;
        }
        if (m_wallet) {
            return;
        }
        m_wallet = KWallet::Wallet::openWallet(KWallet::Wallet::LocalWallet(), 0, KWallet::Wallet::Asynchronous);
        if (!m_wallet) {
            runPending(false);
            return;
        }
        connect(m_wallet, &KWallet::Wallet::walletOpened, this, &AskModule::runPending);
    }

    void runPending(bool opened)
    {
        m_walletFailed = !opened;
        auto pending = std::move(m_pending);
        m_pending.clear();
        if (opened) {
            for (auto &action : pending) {
                action();
            }
        }
        Q_EMIT changed();
    }

    template<typename T>
    void write(const char *key, const T &value)
    {
        m_group.writeEntry(key, value, KConfig::Notify);
        m_group.sync();
        Q_EMIT changed();
    }

    KConfigGroup m_group;
    KWallet::Wallet *m_wallet = nullptr;
    std::vector<std::function<void()>> m_pending;
    bool m_hasKey = false;
    bool m_walletFailed = false;
};

K_PLUGIN_CLASS_WITH_JSON(AskModule, "kcm_@DISTRO_ID@_spotlight.json")

#include "askmodule.moc"
