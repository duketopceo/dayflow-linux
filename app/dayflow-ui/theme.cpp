#include "theme.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QHash>
#include <QPalette>
#include <QRegularExpression>
#include <QTextStream>
#include <QTimer>

namespace {

bool isLightColor(const QColor &c) {
  // Relative luminance heuristic (sRGB weighted).
  const double l = 0.2126 * c.redF() + 0.7152 * c.greenF() + 0.0722 * c.blueF();
  return l > 0.5;
}

QColor blend(const QColor &base, const QColor &over, double alpha) {
  const double inv = 1.0 - alpha;
  return QColor::fromRgbF(
      base.redF() * inv + over.redF() * alpha,
      base.greenF() * inv + over.greenF() * alpha,
      base.blueF() * inv + over.blueF() * alpha);
}

QHash<QString, QColor> parseColorsToml(const QString &path) {
  QHash<QString, QColor> out;
  QFile f(path);
  if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) return out;
  static const QRegularExpression rx(
      QStringLiteral("^\\s*([A-Za-z0-9_-]+)\\s*=\\s*[\"']?(#[0-9A-Fa-f]{6})(?![0-9A-Fa-f])"));
  QTextStream in(&f);
  while (!in.atEnd()) {
    const QString line = in.readLine();
    const auto m = rx.match(line);
    if (m.hasMatch()) {
      const QColor c(m.captured(2));
      if (c.isValid()) out.insert(m.captured(1), c);
    }
  }
  return out;
}

}  // namespace

ThemeColor::ThemeColor(QObject *parent) : QObject(parent) {
  connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] {
    QTimer::singleShot(40, this, &ThemeColor::reload);
  });
  connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] {
    QTimer::singleShot(40, this, &ThemeColor::reload);
  });
  reload();
}

QString ThemeColor::themeStateDir() const {
  const QString xdgState = qEnvironmentVariable("XDG_STATE_HOME");
  const QString base = xdgState.isEmpty() ? (QDir::homePath() + QStringLiteral("/.local/state")) : xdgState;
  return base + QStringLiteral("/omarchy/current");
}

QString ThemeColor::themeColorsPath() const {
  const QString overridePath = qEnvironmentVariable("DAYFLOW_UI_THEME_FILE");
  if (!overridePath.isEmpty()) return overridePath;
  return themeStateDir() + QStringLiteral("/theme/colors.toml");
}

void ThemeColor::rearmWatchers() {
  if (!m_watcher.files().isEmpty()) m_watcher.removePaths(m_watcher.files());
  if (!m_watcher.directories().isEmpty()) m_watcher.removePaths(m_watcher.directories());

  const QString colorsPath = themeColorsPath();
  if (QFileInfo::exists(colorsPath)) {
    m_watcher.addPath(colorsPath);
  }
  const QString colorsParent = QFileInfo(colorsPath).absolutePath();
  if (!colorsParent.isEmpty() && QFileInfo::exists(colorsParent)) {
    m_watcher.addPath(colorsParent);
  }

  const QString stateDir = themeStateDir();
  if (QFileInfo::exists(stateDir)) m_watcher.addPath(stateDir);
  const QString nameFile = stateDir + QStringLiteral("/theme.name");
  if (QFileInfo::exists(nameFile)) m_watcher.addPath(nameFile);
}

void ThemeColor::reload() {
  QColor bg("#0f1217");
  QColor fg("#e6ebf2");
  QColor acc("#5fb4ff");
  QColor urg("#ff5d5d");
  QColor mut("#7d8796");
  QColor surf("#161b24");

  const auto toml = parseColorsToml(themeColorsPath());
  if (!toml.isEmpty()) {
    if (toml.contains("background")) bg = toml.value("background");
    if (toml.contains("foreground")) fg = toml.value("foreground");
    if (toml.contains("accent")) acc = toml.value("accent");
    else if (toml.contains("blue")) acc = toml.value("blue");
    if (toml.contains("urgent")) urg = toml.value("urgent");
    else if (toml.contains("red")) urg = toml.value("red");
    if (toml.contains("muted")) mut = toml.value("muted");
    else if (toml.contains("dark_foreground")) mut = toml.value("dark_foreground");
    else mut = blend(bg, fg, 0.58);
    if (toml.contains("lighter_background")) surf = toml.value("lighter_background");
    else surf = isLightColor(bg) ? blend(bg, fg, 0.04) : blend(bg, fg, 0.06);
  } else if (qGuiApp && qEnvironmentVariable("QT_QPA_PLATFORM") != QLatin1String("offscreen")) {
    const QPalette pal = QGuiApplication::palette();
    const QColor win = pal.color(QPalette::Window);
    const QColor txt = pal.color(QPalette::WindowText);
    if (win.isValid() && txt.isValid() && win != txt) {
      bg = win;
      fg = txt;
      const QColor hl = pal.color(QPalette::Highlight);
      if (hl.isValid()) acc = hl;
      mut = blend(bg, fg, 0.58);
      surf = isLightColor(bg) ? blend(bg, fg, 0.04) : blend(bg, fg, 0.06);
    }
  }

  const bool light = isLightColor(bg);
  const bool diff = bg != m_background || fg != m_foreground || acc != m_accent
      || urg != m_urgent || mut != m_muted || surf != m_surface || light != m_isLight;

  m_background = bg;
  m_foreground = fg;
  m_accent = acc;
  m_urgent = urg;
  m_muted = mut;
  m_surface = surf;
  m_isLight = light;

  rearmWatchers();
  if (diff) emit changed();
}
