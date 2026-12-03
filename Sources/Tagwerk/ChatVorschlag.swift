import SwiftUI
import TagwerkKit

/// Ein Termin oder eine Aufgabe zum Bestätigen (S-025). Nichts wird ohne Klick angelegt.
struct VorschlagKarte: View {
    @Environment(AppModel.self) private var model
    let nachricht: Nachricht
    let vorschlag: EintragVorschlag

    var body: some View {
        let ort = vorschlag.istTermin ? model.kalenderListe.first?.titel : model.erinnerungsListen.first?.titel
        let text = vorschlag.text(ort: ort ?? "", kalender: model.kalender)
        VStack(alignment: .leading, spacing: Space.sm) {
            Label(vorschlag.istTermin ? "Termin" : "Aufgabe", systemImage: vorschlag.istTermin ? "calendar" : "checklist")
                .font(.callout).foregroundStyle(.secondary)
                .gridProbe("vorschlag-art", area: "vorschlag")
            Text(text.titel).font(.headline)
                .accessibilityAddTraits(.isHeader)
                .gridProbe("vorschlag-titel", area: "vorschlag")
            Text(text.wann).font(.callout)
            if !text.ort.isEmpty { Text(text.ort).font(.callout).foregroundStyle(.secondary) }
            switch nachricht.stand {
            case .offen:
                knoepfe
            case .fehlgeschlagen(let satz):
                knoepfe
                Text(satz).font(.callout).foregroundStyle(.red)
            case .angelegt(let id):
                HStack(spacing: Space.sm) {
                    Label("Angelegt", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Spacer()
                    Button(vorschlag.istTermin ? "Im Kalender zeigen" : "In den Aufgaben zeigen") { model.vorschlagZeigen(vorschlag, id: id) }
                        .buttonStyle(.link)
                }
            case .verworfen:
                Text("Nicht angelegt").foregroundStyle(.secondary)
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
        .gridArea("vorschlag", inset: Space.md)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text.vorlesen)
    }

    private var knoepfe: some View {
        HStack(spacing: Space.sm) {
            Button("Verwerfen") { model.vorschlagVerwerfen(nachricht) }
                .help("Nichts anlegen")
            Button("Anlegen") { model.vorschlagBestaetigen(nachricht) }
                .buttonStyle(.borderedProminent)
                .help("Anlegen (Return im leeren Eingabefeld, ⌥⌘Return)")
        }
    }
}
