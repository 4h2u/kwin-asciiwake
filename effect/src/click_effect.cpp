#include <effect/effect.h>
#include <effect/effecthandler.h>
#include <input.h>
#include <input_event_spy.h>
#include <input_event.h>
#include <QDBusConnection>
#include <QDBusInterface>

namespace KWin
{

class ClickSpy : public InputEventSpy
{
public:
    void pointerButton(PointerButtonEvent *event) override
    {
        if (!event || event->state != PointerButtonState::Pressed || event->button != Qt::LeftButton)
            return;
        QDBusInterface bus(QStringLiteral("org.fj.AsciiWake"),
                           QStringLiteral("/org/fj/AsciiWake"),
                           QStringLiteral("org.fj.AsciiWake"),
                           QDBusConnection::sessionBus());
        bus.call(QStringLiteral("SetClick"),
                 int(event->position.x()), int(event->position.y()));
    }
};

class AsciiWakeClickEffect : public Effect
{
    Q_OBJECT
public:
    AsciiWakeClickEffect()
        : m_spy(new ClickSpy)
    {
        input()->installInputEventSpy(m_spy);
    }

    ~AsciiWakeClickEffect() override
    {
        delete m_spy;
    }

    int requestedEffectChainPosition() const override { return 90; }

private:
    ClickSpy *m_spy;
};

KWIN_EFFECT_FACTORY(AsciiWakeClickEffect, "../metadata.json")

} // namespace KWin
#include "click_effect.moc"
