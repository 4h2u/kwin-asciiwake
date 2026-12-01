#include <effect/quickeffect.h>
#include <effect/effecthandler.h>
#include <effect/effectwindow.h>

#include <QQmlComponent>
#include <QUrl>
#include <QStandardPaths>
#include <QPointF>
#include <QTimer>
#include <QFile>
#include <QCryptographicHash>
#include <QDBusConnection>
#include <QDBusInterface>
#include <input_event.h>

namespace KWin
{

static QString mappedLibkwin()
{
    QFile maps(QStringLiteral("/proc/self/maps"));
    if (!maps.open(QIODevice::ReadOnly))
        return {};
    // /proc/self/maps has st_size 0, so QFile::atEnd() is true before the
    // first read. Stop on an empty readLine(), not on atEnd().
    for (;;) {
        const QByteArray line = maps.readLine();
        if (line.isEmpty())
            return {};
        const int slash = line.indexOf('/');
        if (slash < 0)
            continue;
        const QString path = QString::fromUtf8(line.mid(slash).trimmed());
        if (path.contains(QLatin1String("libkwin.so")))
            return path;
    }
}

// Only the mapped library counts. A file under /usr that happens to have
// the same hash is not enough: the greeter must never start this effect.
static bool alphaInstalled()
{
    const QString expectPath = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
        + QStringLiteral("/kwin-alpha/lib.sha256");
    QFile expect(expectPath);
    if (!expect.open(QIODevice::ReadOnly))
        return false;
    const QByteArray want = expect.readLine().trimmed();
    const QString libPath = mappedLibkwin();
    if (want.isEmpty() || !libPath.contains(QLatin1String("kwin-alpha")))
        return false;
    QFile lib(libPath);
    if (!lib.open(QIODevice::ReadOnly))
        return false;
    QCryptographicHash hash(QCryptographicHash::Sha256);
    hash.addData(&lib);
    return hash.result().toHex() == want;
}

class AsciiWakeEffect : public QuickSceneEffect
{
    Q_OBJECT
public:
    AsciiWakeEffect()
    {
        qmlRegisterUncreatableType<AsciiWakeEffect>("org.fj.asciiwake", 1, 0,
            "AsciiWake", QStringLiteral("AsciiWake is created by KWin"));

        const QString path = QStandardPaths::locate(
            QStandardPaths::GenericDataLocation,
            QStringLiteral("kwin/effects/asciiwake/contents/ui/Main.qml"));
        qWarning() << "ASCIIWAKE path" << path;
        if (path.isEmpty()) {
            qWarning() << "ASCIIWAKE no qml; effect disabled";
            return;
        }
        auto *component = new QQmlComponent(effects->qmlEngine(),
            QUrl::fromLocalFile(path), this);
        qWarning() << "ASCIIWAKE component status" << component->status()
                   << component->errors();
        setDelegate(component);
        qWarning() << "ASCIIWAKE delegate" << delegate();
        if (!alphaInstalled()) {
            qWarning() << "ASCIIWAKE alpha patch not loaded; effect disabled";
            return;
        }
        QTimer::singleShot(600, this, [this] {
            qWarning() << "ASCIIWAKE activating";
            setRunning(true);
            // startInternal grabs keyboard and mouse. Painting follows isActive(),
            // not the grab. Release input so clicks reach windows.
            effects->stopMouseInterception(this);
            if (effects->hasKeyboardGrab()) {
                effects->ungrabKeyboard();
            }
            effects->setActiveFullScreenEffect(nullptr);
            qWarning() << "ASCIIWAKE input released / fullscreen flag cleared";
        });
    }

    Q_INVOKABLE bool desktopAt(qreal x, qreal y) const
    {
        const QPointF pos(x, y);
        const auto windows = effects->stackingOrder();
        for (auto *w : windows) {
            if (!w || w->isDeleted() || w->isMinimized() ||
                !w->isOnCurrentDesktop() || w->isDesktop())
                continue;
            if (w->frameGeometry().contains(pos))
                return false;
        }
        return true;
    }

    void pointerButton(PointerButtonEvent *event) override
    {
        if (event && event->state == PointerButtonState::Pressed
            && event->button == Qt::LeftButton
            && desktopAt(event->position.x(), event->position.y())) {
            QDBusInterface bus(QStringLiteral("org.fj.AsciiWake"),
                               QStringLiteral("/org/fj/AsciiWake"),
                               QStringLiteral("org.fj.AsciiWake"),
                               QDBusConnection::sessionBus());
            bus.call(QStringLiteral("SetClick"),
                     int(event->position.x()), int(event->position.y()));
        }
        QuickSceneEffect::pointerButton(event);
        effects->stopMouseInterception(this);
    }

    int requestedEffectChainPosition() const override { return 90; }
};

KWIN_EFFECT_FACTORY(AsciiWakeEffect, "../metadata.json")

} // namespace KWin

#include "effect.moc"
