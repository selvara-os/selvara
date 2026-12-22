// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

#include "usersparse.h"

#include <KLocalizedString>
#include <KPluginFactory>
#include <KQuickConfigModule>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QBuffer>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFont>
#include <QImage>
#include <QLinearGradient>
#include <QPainter>
#include <QProcess>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

#include <functional>

using namespace Qt::StringLiterals;

namespace
{
const QString accountsService = u"org.freedesktop.Accounts"_s;
const QString userInterface = u"org.freedesktop.Accounts.User"_s;
// The privileged helper (automatic login) and the password helper that runs
// as the person, both installed by @DISTRO_ID@-base.
const QString usersHelper = u"/usr/libexec/@DISTRO_ID@/users-helper"_s;
const QString passwordHelper = u"/usr/libexec/@DISTRO_ID@/password-helper"_s;
// Use the avatar library installed with plasma-workspace-data; never copy its
// images into @DISTRO_ID@ packages.
const QString avatarFolder = u"/usr/share/plasma/avatars"_s;
// What a user with no picture of their own had before the initial-letter
// one: the system's default (installed by @DISTRO_ID@-artwork).
const QString oldDefaultAvatar = u"/usr/share/@DISTRO_ID@/avatars/face.png"_s;
constexpr int pictureSize = 512;
// AccountsService takes no icon over 1 MiB.
constexpr qint64 pictureBytes = 1024 * 1024;

QString lockerConfig()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/kscreenlockerrc"_s;
}

// The screen locker (kscreenlocker 6.3, inside KWin) reads kscreenlockerrc
// only when the session starts or when asked to: without this, a changed
// RequirePassword only took effect at the next login. org.kde.screensaver
// configure() is what the stock Screen Locking settings call.
void reloadLocker()
{
    const QDBusMessage message = QDBusMessage::createMethodCall(u"org.kde.screensaver"_s, u"/ScreenSaver"_s, u"org.kde.screensaver"_s, u"configure"_s);
    QDBusConnection::sessionBus().asyncCall(message);
}

// What the option "without a password" kept of the lock settings.
QString noPasswordState()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/@DISTRO_ID@/no-password-previous.conf"_s;
}

QByteArray readFile(const QString &path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

// SDDM reads /usr/lib/sddm/sddm.conf.d, then /etc/sddm.conf.d (each in file
// name order), then /etc/sddm.conf; later settings win.
QList<QByteArray> sddmConfigs()
{
    QList<QByteArray> configs;
    for (const QString &folder : {u"/usr/lib/sddm/sddm.conf.d"_s, u"/etc/sddm.conf.d"_s}) {
        const QStringList files = QDir(folder).entryList({u"*.conf"_s}, QDir::Files, QDir::Name);
        for (const QString &file : files) {
            configs << readFile(folder + u'/' + file);
        }
    }
    configs << readFile(u"/etc/sddm.conf"_s);
    return configs;
}

QString home()
{
    return QStandardPaths::writableLocation(QStandardPaths::HomeLocation);
}
}

// Settings > Users: the person's name, picture, password, account type and
// automatic login, through AccountsService and two small helpers. The page
// is for the person who is signed in; other accounts are not shown.
class UsersModule : public KQuickConfigModule
{
    Q_OBJECT
    Q_PROPERTY(QString userName READ userName CONSTANT)
    Q_PROPERTY(QString realName READ realName NOTIFY changed)
    Q_PROPERTY(QString initial READ initial NOTIFY changed)
    Q_PROPERTY(QString colorA READ colorA NOTIFY changed)
    Q_PROPERTY(QString colorB READ colorB NOTIFY changed)
    Q_PROPERTY(QString pictureUrl READ pictureUrl NOTIFY changed)
    Q_PROPERTY(bool administrator READ administrator NOTIFY changed)
    Q_PROPERTY(bool canChangeType READ canChangeType NOTIFY changed)
    Q_PROPERTY(bool autoLogin READ autoLogin NOTIFY changed)
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool noPassword READ noPassword NOTIFY changed)
    Q_PROPERTY(bool diskEncrypted READ diskEncrypted CONSTANT)
    Q_PROPERTY(QVariantList avatars READ avatars CONSTANT)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString message READ message NOTIFY messageChanged)
    Q_PROPERTY(bool messageIsError READ messageIsError NOTIFY messageChanged)

public:
    UsersModule(QObject *parent, const KPluginMetaData &data)
        : KQuickConfigModule(parent, data)
        , m_userName(QString::fromLocal8Bit(qgetenv("USER")))
    {
        setButtons(NoAdditionalButton);
        QVariantList set = UsersPlan::avatarSet(avatarFolder);
        // Our own photographs after the stock ones.
        set += UsersPlan::avatarSet(u"/usr/share/@DISTRO_ID@/avatars"_s);
        for (qsizetype i = 0; i < set.size(); ++i) {
            QVariantMap entry = set.at(i).toMap();
            entry.insert(u"index"_s, i + 1);
            set[i] = entry;
        }
        for (QVariant &entry : set) {
            QVariantMap map = entry.toMap();
            map.insert(u"name"_s, map.value(u"id"_s).toString());
            map.insert(u"url"_s, QUrl::fromLocalFile(map.value(u"path"_s).toString()));
            entry = map;
        }
        m_avatars = set;
    }

    QString userName() const { return m_userName; }
    QString realName() const { return m_realName; }
    QString initial() const { return UsersPlan::initialOf(m_realName, m_userName); }
    QString colorA() const { return UsersPlan::colorsFor(m_userName).first.name(); }
    QString colorB() const { return UsersPlan::colorsFor(m_userName).second.name(); }
    QString pictureUrl() const { return m_pictureUrl; }
    bool administrator() const { return m_admin; }
    bool canChangeType() const { return m_available && (!m_admin || UsersPlan::canLeaveAdmins(readFile(u"/etc/group"_s), m_userName)); }
    bool autoLogin() const { return m_autoLogin; }
    bool available() const { return m_available; }
    bool noPassword() const { return UsersPlan::noPasswordActive(noPasswordState()); }
    bool diskEncrypted() const { return UsersPlan::hasEncryptedDisk(readFile(u"/etc/crypttab"_s)); }
    QVariantList avatars() const { return m_avatars; }
    bool busy() const { return m_busy > 0; }
    QString message() const { return m_message; }
    bool messageIsError() const { return m_error; }

    // The page was opened (or something changed).
    Q_INVOKABLE void refresh()
    {
        m_autoLogin = UsersPlan::autologinUser(sddmConfigs()) == m_userName;
        auto find = QDBusMessage::createMethodCall(accountsService, u"/org/freedesktop/Accounts"_s, accountsService, u"FindUserByName"_s);
        find.setArguments({m_userName});
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(find, 5000), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            const QDBusPendingReply<QDBusObjectPath> reply = *w;
            if (reply.isError()) {
                m_available = false;
                // Without AccountsService the name and picture are still shown.
                m_pictureUrl = pictureFromFile(home() + u"/.face.icon"_s);
                Q_EMIT changed();
                return;
            }
            m_available = true;
            m_path = reply.value().path();
            readProperties();
        });
        Q_EMIT changed();
    }

    Q_INVOKABLE void saveRealName(const QString &text)
    {
        const QString name = UsersPlan::cleanRealName(text);
        if (name.isEmpty() || name == m_realName || !m_available) {
            return;
        }
        call(u"SetRealName"_s, {name}, [this](const QString &error) {
            if (error.isEmpty()) {
                report(i18nc("@info", "Your name was changed."), false);
            } else {
                report(i18nc("@info", "Your name could not be changed: %1", error), true);
            }
            refresh();
        });
    }

    Q_INVOKABLE void setAdministrator(bool admin)
    {
        if (admin == m_admin || !canChangeType()) {
            return;
        }
        call(u"SetAccountType"_s, {admin ? 1 : 0}, [this](const QString &error) {
            if (!error.isEmpty()) {
                report(i18nc("@info %1 is the reason", "The account type could not be changed: %1", error), true);
            } else {
                report(i18nc("@info", "The account type was changed."), false);
            }
            refresh();
        });
    }

    Q_INVOKABLE void setAutoLogin(bool enable)
    {
        if (enable == m_autoLogin) {
            return;
        }
        runAutoLogin(enable, [this, enable](bool ok) {
            if (ok) {
                report(enable ? i18nc("@info", "You will be signed in automatically when the computer starts.")
                              : i18nc("@info", "You will be asked for your password when the computer starts."),
                       false);
            }
            refresh();
        });
    }

    // "Use this computer without a password": automatic login and no password
    // on the lock screen or after sleep. The account keeps its password, which
    // installing and system settings still ask for.
    Q_INVOKABLE void setNoPassword(bool enable)
    {
        if (enable == noPassword()) {
            return;
        }
        if (enable) {
            if (!UsersPlan::enableNoPassword(lockerConfig(), noPasswordState(), m_autoLogin)) {
                report(i18nc("@info", "The setting could not be saved. Nothing was changed; try again."), true);
                return;
            }
            if (!m_autoLogin) {
                // Asks for the administrator's password; if refused, the lock
                // settings go back as they were.
                runAutoLogin(true, [this](bool ok) {
                    if (!ok) {
                        UsersPlan::disableNoPassword(lockerConfig(), noPasswordState());
                    } else {
                        reloadLocker();
                        report(i18nc("@info", "This computer will no longer ask for your password to sign in or unlock."), false);
                    }
                    refresh();
                });
                return;
            }
            reloadLocker();
            report(i18nc("@info", "This computer will no longer ask for your password to sign in or unlock."), false);
            refresh();
            return;
        }
        bool autoLoginBefore = true;
        if (!UsersPlan::disableNoPassword(lockerConfig(), noPasswordState(), &autoLoginBefore)) {
            report(i18nc("@info", "The setting could not be saved. Nothing was changed; try again."), true);
            return;
        }
        reloadLocker();
        if (!autoLoginBefore && m_autoLogin) {
            runAutoLogin(false, [this](bool) {
                report(i18nc("@info", "This computer will ask for your password again."), false);
                refresh();
            });
            return;
        }
        report(i18nc("@info", "This computer will ask for your password again."), false);
        refresh();
    }

    // Only a file offered by the Plasma avatar package may be selected here.
    Q_INVOKABLE void chooseAvatar(const QString &path)
    {
        const QString file = QFileInfo(path).canonicalFilePath();
        if (!UsersPlan::isAvatarInSet(file, m_avatars)) {
            return;
        }
        applyPicture(QImage(file), file.endsWith(u".jpg"_s) ? u"JPEG"_s : u"PNG"_s);
    }

    // A photo of the person's own.
    Q_INVOKABLE void choosePhoto(const QUrl &url)
    {
        QImage image(url.toLocalFile());
        if (image.isNull()) {
            report(i18nc("@info", "That file could not be opened as a picture. Choose a photo in JPEG, PNG or WebP."), true);
            return;
        }
        const int side = qMin(image.width(), image.height());
        image = image.copy((image.width() - side) / 2, (image.height() - side) / 2, side, side);
        applyPicture(image, image.hasAlphaChannel() ? u"PNG"_s : u"JPEG"_s);
    }

    // The default: the first letter of the name on a colour.
    Q_INVOKABLE void useInitialAvatar()
    {
        applyPicture(initialPicture(m_realName, m_userName), u"PNG"_s);
    }

    Q_INVOKABLE void changePassword(const QString &current, const QString &next)
    {
        if (current.isEmpty() || next.isEmpty()) {
            return;
        }
        if (!QFileInfo(passwordHelper).isExecutable()) {
            report(i18nc("@info", "The password could not be changed. Nothing was changed; try again in a moment."), true);
            return;
        }
        ++m_busy;
        Q_EMIT busyChanged();
        auto *process = new QProcess(this);
        connect(process, &QProcess::finished, this, [this, process](int code, QProcess::ExitStatus status) {
            const QByteArray reason = process->readAllStandardError();
            process->deleteLater();
            --m_busy;
            Q_EMIT busyChanged();
            const int result = status == QProcess::NormalExit ? code : 1;
            if (result == 0) {
                report(i18nc("@info", "Your password was changed."), false);
            } else {
                report(UsersPlan::passwordProblem(result, reason), true);
            }
            Q_EMIT passwordFinished(result == 0);
        });
        connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                process->deleteLater();
                --m_busy;
                Q_EMIT busyChanged();
                report(UsersPlan::passwordProblem(1, {}), true);
                Q_EMIT passwordFinished(false);
            }
        });
        process->start(passwordHelper, {});
        // Both passwords go to the helper's standard input, never to its
        // arguments or environment, and are not kept or logged here.
        process->write(current.toUtf8() + '\n' + next.toUtf8() + '\n');
        process->closeWriteChannel();
    }

Q_SIGNALS:
    void changed();
    void busyChanged();
    void messageChanged();
    void passwordFinished(bool changed);

private:
    // Automatic login through the privileged helper; done(true) when changed.
    // Says what went wrong itself.
    void runAutoLogin(bool enable, std::function<void(bool)> done)
    {
        const QString pkexec = QStandardPaths::findExecutable(u"pkexec"_s);
        if (pkexec.isEmpty() || !QFileInfo::exists(usersHelper)) {
            report(i18nc("@info", "Automatic login is not available on this system."), true);
            done(false);
            return;
        }
        ++m_busy;
        Q_EMIT busyChanged();
        auto *process = new QProcess(this);
        auto finish = [this, process, done](bool ok, const QString &problem) {
            process->deleteLater();
            --m_busy;
            Q_EMIT busyChanged();
            if (!ok) {
                report(problem, true);
            }
            done(ok);
        };
        connect(process, &QProcess::finished, this, [finish](int code, QProcess::ExitStatus status) {
            if (status == QProcess::NormalExit && code == 0) {
                finish(true, {});
            } else if (code == 126 || code == 127) {
                finish(false, i18nc("@info", "It was not allowed, so nothing was changed."));
            } else {
                finish(false, i18nc("@info", "Automatic login could not be changed. Nothing was changed; try again."));
            }
        });
        connect(process, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) {
                finish(false, i18nc("@info", "Automatic login could not be changed. Nothing was changed; try again."));
            }
        });
        process->start(pkexec, {usersHelper, u"autologin"_s, enable ? u"on"_s : u"off"_s});
    }

    // An AccountsService method of the person's own account; the policy agent
    // asks for the password when the action needs it.
    void call(const QString &method, const QVariantList &arguments, std::function<void(const QString &)> done)
    {
        QDBusMessage message = QDBusMessage::createMethodCall(accountsService, m_path, userInterface, method);
        message.setArguments(arguments);
        message.setInteractiveAuthorizationAllowed(true);
        ++m_busy;
        Q_EMIT busyChanged();
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(message, 120000), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, done](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            --m_busy;
            Q_EMIT busyChanged();
            const QDBusPendingReply<> reply = *w;
            done(reply.isError() ? friendlyError(reply.error().name(), reply.error().message()) : QString());
        });
    }

    static QString friendlyError(const QString &name, const QString &message)
    {
        if (name.contains(u"PermissionDenied"_s) || name.contains(u"NotAuthorized"_s) || message.contains(u"Not authorized"_s)) {
            return i18nc("@info", "it was not allowed.");
        }
        return message;
    }

    void readProperties()
    {
        auto get = QDBusMessage::createMethodCall(accountsService, m_path, u"org.freedesktop.DBus.Properties"_s, u"GetAll"_s);
        get.setArguments({userInterface});
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(get, 5000), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            const QDBusPendingReply<QVariantMap> reply = *w;
            if (reply.isError()) {
                return;
            }
            const QVariantMap properties = reply.value();
            m_realName = properties.value(u"RealName"_s).toString();
            m_admin = properties.value(u"AccountType"_s).toInt() == 1;
            const QString icon = properties.value(u"IconFile"_s).toString();
            m_pictureUrl = pictureFromFile(icon.isEmpty() ? home() + u"/.face.icon"_s : icon);
            Q_EMIT changed();
        });
    }

    // The picture to show for a file, or nothing when there is none worth
    // showing: a missing file, one from the stock KDE set, or the old
    // default, for which the page draws the initial letter instead.
    QString pictureFromFile(const QString &path)
    {
        const QString file = QFileInfo(path).canonicalFilePath();
        if (file.isEmpty() || UsersPlan::isStockAvatar(file)) {
            return {};
        }
        if (QFileInfo::exists(oldDefaultAvatar) && readFile(file) == readFile(oldDefaultAvatar)) {
            return {};
        }
        // The version makes the page reload a picture that changed under the same name.
        return QUrl::fromLocalFile(file).toString() + u"?v="_s + QString::number(++m_version);
    }

    static QImage initialPicture(const QString &realName, const QString &userName)
    {
        QImage image(pictureSize, pictureSize, QImage::Format_ARGB32);
        const auto colors = UsersPlan::colorsFor(userName);
        QLinearGradient gradient(0, 0, pictureSize, pictureSize);
        gradient.setColorAt(0, colors.first);
        gradient.setColorAt(1, colors.second);
        QPainter painter(&image);
        painter.setRenderHint(QPainter::Antialiasing);
        painter.setRenderHint(QPainter::TextAntialiasing);
        painter.fillRect(image.rect(), gradient);
        QFont font(u"Geist"_s);
        font.setPixelSize(pictureSize * 52 / 100);
        font.setWeight(QFont::DemiBold);
        painter.setFont(font);
        painter.setPen(Qt::white);
        painter.drawText(image.rect(), Qt::AlignCenter, UsersPlan::initialOf(realName, userName));
        painter.end();
        return image;
    }

    // Writes the picture where every surface reads it (~/.face, the link
    // ~/.face.icon that KDE components follow) and tells AccountsService, whose
    // copy the login screen shows because it cannot read the home folder.
    void applyPicture(QImage image, const QString &format)
    {
        if (image.isNull() || !m_available) {
            report(i18nc("@info", "The picture could not be changed. Nothing was changed; try again."), true);
            return;
        }
        image = image.scaled(pictureSize, pictureSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        const QString face = home() + u"/.face"_s;
        const QString link = home() + u"/.face.icon"_s;
        // For PNG Qt reads the quality as how little to compress: 92 wrote a
        // 512 pixel picture of over 1 MiB, which the login screen refused.
        const int quality = format == u"PNG"_s ? 0 : 92;
        QByteArray bytes;
        for (int side = pictureSize; side >= 128; side = side * 3 / 4) {
            const QImage sized = side == pictureSize ? image : image.scaled(side, side, Qt::KeepAspectRatio, Qt::SmoothTransformation);
            bytes.clear();
            QBuffer buffer(&bytes);
            if (!buffer.open(QIODevice::WriteOnly) || !sized.save(&buffer, format.toLatin1().constData(), quality)) {
                bytes.clear();
                break;
            }
            if (bytes.size() < pictureBytes) {
                break;
            }
        }
        QSaveFile out(face);
        if (bytes.isEmpty() || !out.open(QIODevice::WriteOnly) || out.write(bytes) != bytes.size() || !out.commit()) {
            report(i18nc("@info", "The picture could not be saved in your home folder. Nothing was changed."), true);
            return;
        }
        // The login screen reads it as another user.
        QFile::setPermissions(face, QFile::ReadOwner | QFile::WriteOwner | QFile::ReadGroup | QFile::ReadOther);
        if (QFileInfo(link).isSymLink() || QFileInfo::exists(link)) {
            QFile::remove(link);
        }
        QFile::link(u".face"_s, link);
        call(u"SetIconFile"_s, {face}, [this](const QString &error) {
            if (error.isEmpty()) {
                report(i18nc("@info", "Your picture was changed."), false);
            } else {
                report(i18nc("@info %1 is the reason", "Your picture was changed here, but the login screen could not be updated: %1", error), true);
            }
            refresh();
        });
    }

    void report(const QString &text, bool error)
    {
        m_message = text;
        m_error = error;
        Q_EMIT messageChanged();
    }

    QString m_userName;
    QString m_realName;
    QString m_path;
    QString m_pictureUrl;
    QString m_message;
    QVariantList m_avatars;
    bool m_admin = false;
    bool m_autoLogin = false;
    bool m_available = false;
    bool m_error = false;
    int m_busy = 0;
    int m_version = 0;
};

K_PLUGIN_CLASS_WITH_JSON(UsersModule, "kcm_@DISTRO_ID@_users.json")

#include "usersmodule.moc"
