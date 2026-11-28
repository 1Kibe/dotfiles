import QtQuick
import qs.theme

// The material choice, the same in Configurações → Temas and in the custom
// theme editor: Sólido | OLED | Vidro (em breve), and a line saying what is
// chosen. `idle`: the OLED is chosen but the flavor is light, so it is not
// in use. Only emits picked(value); whoever uses it decides what to do.
Column {
    id: root

    property string value: "solid"
    property bool idle: false
    signal picked(string value)

    spacing: 8

    Segmented {
        options: [{ value: "solid", label: "Sólido" }, { value: "oled", label: "OLED" },
                  { value: "glass", label: "Vidro (em breve)", soon: true }]
        value: root.value
        onPicked: v => {
            if (v === "solid" || v === "oled")
                root.picked(v)
        }
    }
    Text {
        width: root.width
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        color: root.idle ? Theme.yellow : Theme.fg4
        font.family: Theme.fontPanels
        font.pointSize: Theme.fontSize - 1
        text: root.idle ? "OLED inativo: este sabor é claro. A escolha está guardada e volta a valer num sabor escuro."
              : root.value === "oled"
                ? "Fundo preto de verdade, sem transparência, borda fina no lugar de sombra. Só vale em sabor escuro."
                : "Como sempre foi: a transparência segue Superfícies e cursor."
    }
}
