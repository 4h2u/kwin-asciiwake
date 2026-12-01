import QtQuick
import QtQuick.Window

Item {
    id: root
    width: 1920
    height: 1200

    Image {
        id: base
        anchors.fill: parent
        source: baseSource
        fillMode: Image.Stretch
        cache: true
        visible: false
    }
    Image {
        id: mask
        anchors.fill: parent
        source: maskSource
        fillMode: Image.Stretch
        cache: true
        visible: false
    }

    ShaderEffect {
        id: fx
        anchors.fill: parent
        property variant src: base
        property variant msk: mask
        property real mx: -1
        property real my: -1
        property real t: 0
        property real clickT: -10
        property real aspect: width / Math.max(1, height)
        fragmentShader: "
            varying highp vec2 qt_TexCoord0;
            uniform sampler2D src;
            uniform sampler2D msk;
            uniform highp float mx;
            uniform highp float my;
            uniform highp float t;
            uniform highp float clickT;
            uniform highp float aspect;
            void main() {
                vec2 uv = qt_TexCoord0;
                vec2 d = uv - vec2(mx, my);
                d.x *= aspect;
                float dist = length(d);
                float infl = smoothstep(0.18, 0.0, dist);
                vec2 dir = normalize(d + vec2(0.00001));
                float mk = texture2D(msk, uv).r;
                vec2 off = dir * infl * 0.018 * mk;
                vec4 col = texture2D(src, uv + off);
                float ring = smoothstep(0.006, 0.0, abs(dist - (t - clickT) * 0.35));
                col.rgb += vec3(0.0, 0.9, 0.4) * ring * 0.5;
                float scan = 0.94 + 0.06 * sin(uv.y * 900.0 + t * 8.0);
                col.rgb *= scan;
                gl_FragColor = col;
            }
        "
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onPositionChanged: function(mouse) {
            fx.mx = mouse.x / root.width
            fx.my = mouse.y / root.height
        }
        onClicked: {
            fx.clickT = fx.t
        }
    }

    FrameAnimation {
        running: true
        onTriggered: {
            fx.t += frameTime
            if (fx.mx < 0) {
                fx.mx = 0.75
                fx.my = 0.75
            }
        }
    }
}
