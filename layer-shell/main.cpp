#include <QGuiApplication>
#include <QQmlContext>
#include <QQuickView>
#include <QUrl>
#include <LayerShellQt/Shell>
#include <LayerShellQt/Window>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    LayerShellQt::Shell::useLayerShell();

    QQuickView view;
    view.resize(1920, 1200);
    view.setColor(Qt::black);
    view.setResizeMode(QQuickView::SizeRootObjectToView);
    view.rootContext()->setContextProperty(
        "baseSource", QUrl::fromLocalFile(
            qEnvironmentVariable("AW_BASE", "~/.local/share/plasma/wallpapers/org.fj.asciiwake/contents/ui/base.png")));
    view.rootContext()->setContextProperty(
        "maskSource", QUrl::fromLocalFile(qEnvironmentVariable("AW_MASK", "")));
    view.setSource(QUrl::fromLocalFile(
        QStringLiteral(AW_QML_DIR) + "/Main.qml"));

    const bool windowed = qEnvironmentVariableIsSet("AW_WINDOWED");
    if (!windowed) if (auto *layer = LayerShellQt::Window::get(&view)) {
        layer->setLayer(qEnvironmentVariableIsSet("AW_LAYER_TOP")
                            ? LayerShellQt::Window::LayerTop
                            : LayerShellQt::Window::LayerBackground);
        layer->setAnchors({LayerShellQt::Window::AnchorLeft,
                           LayerShellQt::Window::AnchorRight,
                           LayerShellQt::Window::AnchorTop,
                           LayerShellQt::Window::AnchorBottom});
        layer->setExclusiveZone(-1);
        layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        layer->setScope(QStringLiteral("asciiwake-background"));
    }
    view.show();
    return app.exec();
}
