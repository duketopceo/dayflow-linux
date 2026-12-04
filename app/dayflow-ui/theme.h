#pragma once
#include <QColor>
#include <QFileSystemWatcher>
#include <QObject>
#include <QQmlEngine>
#include <QString>

// qs.Commons.Color for the standalone host. This is a C++ singleton on
// purpose: Qt 6.12 added a built-in QtQuick `Color` singleton, and the tab
// QML does an unversioned `import QtQuick` (Omarchy's own files pin 6.11 to
// dodge this). A QML-file singleton loses that name clash; a C++-registered
// one wins it.
//
// Reads Omarchy's active theme (`~/.local/state/omarchy/current/theme/colors.toml`,
// or `DAYFLOW_UI_THEME_FILE` for tests/previews) and watches for live theme
// changes. Falls back to the system QPalette / clean dark defaults when
// running outside Omarchy.
class ThemeColor : public QObject {
  Q_OBJECT
  QML_NAMED_ELEMENT(Color)
  QML_SINGLETON
  Q_PROPERTY(QColor foreground READ foreground NOTIFY changed)
  Q_PROPERTY(QColor background READ background NOTIFY changed)
  Q_PROPERTY(QColor accent READ accent NOTIFY changed)
  Q_PROPERTY(QColor urgent READ urgent NOTIFY changed)
  Q_PROPERTY(QColor muted READ muted NOTIFY changed)
  Q_PROPERTY(QColor surface READ surface NOTIFY changed)
  Q_PROPERTY(bool isLight READ isLight NOTIFY changed)
public:
  explicit ThemeColor(QObject *parent = nullptr);

  QColor foreground() const { return m_foreground; }
  QColor background() const { return m_background; }
  QColor accent() const { return m_accent; }
  QColor urgent() const { return m_urgent; }
  QColor muted() const { return m_muted; }
  QColor surface() const { return m_surface; }
  bool isLight() const { return m_isLight; }

signals:
  void changed();

private:
  void reload();
  void rearmWatchers();
  QString themeColorsPath() const;
  QString themeStateDir() const;

  QFileSystemWatcher m_watcher;
  QColor m_foreground{"#e6ebf2"};
  QColor m_background{"#0f1217"};
  QColor m_accent{"#5fb4ff"};
  QColor m_urgent{"#ff5d5d"};
  QColor m_muted{"#7d8796"};
  QColor m_surface{"#161b24"};
  bool m_isLight = false;
};
