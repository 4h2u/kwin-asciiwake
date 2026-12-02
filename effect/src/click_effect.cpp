#include <effect/effect.h>
#include <effect/effecthandler.h>
#include <input_event.h>
#include <QDBusConnection>
#include <QDBusInterface>

namespace KWin
{

class AsciiWakeClickEffect : public Effect
{
    Q_OBJECT
public:
    AsciiWakeClickEffect() = default;

    void pointerButton(PointerButtonEvent *event) override
    {
        if (!event || event->state != PointerButtonState::Pressed || event->button != Qt::LeftButton) {
            Effect::pointerButton(event);
            return;
        }
        QDBusInterface bus(QStringLiteral("org.fj.AsciiWake"),
                           QStringLiteral("/org/fj/AsciiWake"),
                           QStringLiteral("org.fj.AsciiWake"),
                           QDBusConnection::sessionBus());
        bus.call(QStringLiteral("SetClick"),
                 int(event->position.x()), int(event->position.y()));
        Effect::pointerButton(event);
    }

    int requestedEffectChainPosition() const override { return 90; }
};

KWIN_EFFECT_FACTORY(AsciiWakeClickEffect, "../metadata.json")

} // namespace KWin
#include "click_effect.moc"
