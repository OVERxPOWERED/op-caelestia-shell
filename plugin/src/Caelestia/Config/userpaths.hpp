#pragma once

#include <qfileinfo.h>
#include <qstandardpaths.h>
#include <qstring.h>

#include "settings/objectnode.hpp"
#include "common.hpp"

namespace caelestia::config {

using Qt::StringLiterals::operator""_s;

class UserPaths : public settings::ObjectNode {
    CONFIG_NODE_NO_CTOR(UserPaths, settings::ObjectNode)
    QML_ANONYMOUS

    CONFIG_GLOBAL_PROPERTY(QString, themeName, u"Nebula"_s)
    CONFIG_GLOBAL_PROPERTY(
        QString, wallpaperDir, QStandardPaths::writableLocation(QStandardPaths::PicturesLocation) + u"/Wallpapers"_s)
    CONFIG_GLOBAL_PROPERTY(QString, liveWallpaperDir,
        QStandardPaths::writableLocation(QStandardPaths::PicturesLocation) + u"/LiveWallpapers"_s)
    CONFIG_GLOBAL_PROPERTY(
        QString, lyricsDir, QStandardPaths::writableLocation(QStandardPaths::MusicLocation) + u"/Lyrics/"_s)
    CONFIG_PROPERTY(QString, customSessionGif, {})
    CONFIG_PROPERTY(QString, customMediaGif, {})
    CONFIG_PROPERTY(QString, customLockGif, {})
    CONFIG_PROPERTY(QString, customNotifBg, {})
    CONFIG_PROPERTY(QString, noNotifsPic, u"root:/assets/dino.png"_s)
    CONFIG_PROPERTY(QString, lockNoNotifsPic, u"root:/assets/dino.png"_s)

    Q_PROPERTY(QString sessionGif READ sessionGif NOTIFY assetsChanged)
    Q_PROPERTY(QString mediaGif READ mediaGif NOTIFY assetsChanged)
    Q_PROPERTY(QString lockGif READ lockGif NOTIFY assetsChanged)
    Q_PROPERTY(QString notifBg READ notifBg NOTIFY assetsChanged)
    Q_PROPERTY(QString defaultWall READ defaultWall NOTIFY assetsChanged)

public:
    explicit UserPaths(UserPaths* fallback = nullptr, QObject* parent = nullptr, bool globalOnly = false)
        : settings::ObjectNode(fallback, parent, globalOnly) {
        connect(this, &UserPaths::themeNameChanged, this, &UserPaths::assetsChanged);
        connect(this, &UserPaths::customSessionGifChanged, this, &UserPaths::assetsChanged);
        connect(this, &UserPaths::customMediaGifChanged, this, &UserPaths::assetsChanged);
        connect(this, &UserPaths::customLockGifChanged, this, &UserPaths::assetsChanged);
        connect(this, &UserPaths::customNotifBgChanged, this, &UserPaths::assetsChanged);
    }

    [[nodiscard]] QString sessionGif() const {
        return m_customSessionGif.isEmpty() ? themeAsset(u"session.gif"_s) : m_customSessionGif;
    }
    [[nodiscard]] QString mediaGif() const {
        return m_customMediaGif.isEmpty() ? themeAsset(u"media.gif"_s) : m_customMediaGif;
    }
    [[nodiscard]] QString lockGif() const {
        return m_customLockGif.isEmpty() ? themeAsset(u"lock.gif"_s) : m_customLockGif;
    }
    [[nodiscard]] QString notifBg() const {
        return m_customNotifBg.isEmpty() ? themeAsset(u"notif.png"_s) : m_customNotifBg;
    }
    [[nodiscard]] QString defaultWall() const {
        return themeAsset(u"wallpaper.jpg"_s);
    }

signals:
    void assetsChanged();

private:
    [[nodiscard]] QString themeAsset(const QString& fileName) const {
        const auto& theme = m_themeName.isEmpty() ? u"Nebula"_s : m_themeName;
        // Themes the user added (~/.local/share/op-caelestia/themes/<name>/) win over the bundled ones
        const auto mine = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/op-caelestia/themes/"_s
            + theme + u"/"_s + fileName;
        if (QFileInfo::exists(mine))
            return mine;
        return u"root:/assets/themes/"_s + theme + u"/"_s + fileName;
    }
};

} // namespace caelestia::config
