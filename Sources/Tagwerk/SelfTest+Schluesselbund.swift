import Foundation
import TagwerkKit

/// Feintuning 7: der Schlüsselbund wird höchstens einmal je Start gelesen. Teil „schluesselbund“; im Prüfmodus liegt
/// der Tresor im Arbeitsspeicher.
extension SelfTest {
    static func schluesselbund(model: AppModel) async {
        let vorher = Schluesselbund.tresor.lesungen
        for _ in 0..<10 {
            for konto in model.mail.konten { _ = Schluesselbund.lesen(dienst: Schluesselbund.maildienst, konto: konto.adresse) }
            _ = Schluesselbund.lesen()
        }
        check("Feintuning 7 zehn Abrufe aller Postfächer und des Schlüssels lesen den Schlüsselbund nicht noch einmal",
              Schluesselbund.tresor.lesungen == max(vorher, 1), "\(vorher) → \(Schluesselbund.tresor.lesungen) Mal gelesen")
        check("Feintuning 7 seit dem Start höchstens ein Mal gelesen", Schluesselbund.tresor.lesungen <= 1,
              "\(Schluesselbund.tresor.lesungen) Mal")
        check("Feintuning 7 im Prüfmodus nie der echte Schlüsselbund", Store.isOverridden)
    }
}
