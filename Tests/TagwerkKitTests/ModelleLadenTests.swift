import Foundation
import Testing
@testable import TagwerkKit

/// Was „Modelle laden“ (S-048, S-049) ins Internet darf und welchen Weg jede Anfrage nimmt; „Im Chat ausprobieren“ (S-050).
@MainActor
@Suite("S-048 Modelle laden: Ziele und Weg durch die Pforte")
struct ModelleLadenTests {
    @Test("S-048 Modelle laden darf an ollama.com, registry.ollama.ai, huggingface.co und die Dateiserver von Hugging Face")
    func ziele() {
        let zweck = Zweck.modelleLaden
        for host in ["ollama.com", "registry.ollama.ai", "huggingface.co", "HuggingFace.co", "cas-bridge.xethub.hf.co",
                     "us.aws.cdn.hf.co", "cdn-lfs.huggingface.co", "cdn-lfs-us-1.hf.co"] {
            #expect(zweck.erlaubt(host), "\(host)")
        }
        for host in ["", "hf.co.example.com", "evilhf.co", "nothuggingface.co", "www.ollama.com.example.com", "example.com",
                     "api.open-meteo.com", "127.0.0.1"] {
            #expect(!zweck.erlaubt(host), "\(host)")
        }
        // Die anderen Zwecke bekommen keine Unterrechner dazu.
        #expect(!Zweck.wetter.erlaubt("x.api.open-meteo.com"))
        #expect(Zweck.wetter.erlaubt("api.open-meteo.com"))
        #expect(Zweck.allCases.filter { !$0.zielBereiche.isEmpty } == [.modelleLaden])
    }

    @Test("S-048 Ollama auf diesem Mac ist kein Internet; lädt Ollama ein Modell, geht das durch die Pforte an die Registry")
    func wegLokal() {
        let zweck = Zweck.modelleLaden
        #expect(Pfortenweg.fuer(URL(string: "http://127.0.0.1:11434/api/version")!, zweck: zweck) == .lokal)
        #expect(Pfortenweg.fuer(URL(string: "http://localhost:11434/api/tags")!, zweck: zweck) == .lokal)
        #expect(Pfortenweg.fuer(URL(string: "http://[::1]:11434/api/version")!, zweck: zweck) == .lokal)
        #expect(Pfortenweg.fuer(URL(string: "http://127.0.0.1:11434/api/pull")!, zweck: zweck) == .ueberProgramm(ziel: "registry.ollama.ai"))
        #expect(Pfortenweg.fuer(URL(string: "file:///tmp/x")!, zweck: zweck) == .abgelehnt(ziel: ""))
    }

    @Test("S-048 ins Internet nur über https an die Ziele des Zwecks, sonst abgelehnt")
    func wegInternet() {
        let zweck = Zweck.modelleLaden
        #expect(Pfortenweg.fuer(URL(string: "https://ollama.com/search?q=qwen")!, zweck: zweck) == .internet(ziel: "ollama.com"))
        #expect(Pfortenweg.fuer(URL(string: "https://huggingface.co/org/repo/resolve/main/a.gguf")!, zweck: zweck) == .internet(ziel: "huggingface.co"))
        #expect(Pfortenweg.fuer(URL(string: "https://us.aws.cdn.hf.co/xet-bridge-us/abc")!, zweck: zweck) == .internet(ziel: "us.aws.cdn.hf.co"))
        #expect(Pfortenweg.fuer(URL(string: "http://ollama.com/search")!, zweck: zweck) == .abgelehnt(ziel: "ollama.com"))
        #expect(Pfortenweg.fuer(URL(string: "https://example.com/")!, zweck: zweck) == .abgelehnt(ziel: "example.com"))
        #expect(Pfortenweg.fuer(URL(string: "https://ollama.com/")!, zweck: .wetter) == .abgelehnt(ziel: "ollama.com"))
    }

    @Test("S-048 eine lange Verbindung für Modelle laden fragt, steht im Protokoll und lässt die Leuchte zählen")
    func verbindung() async throws {
        let pforte = Internetpforte(transport: KeinNetz())
        var gefragt: [Zweck] = []
        pforte.fragen = { zweck in gefragt.append(zweck); return true }
        let id = try await pforte.verbindungBeginnen(.modelleLaden, ziel: "cas-bridge.xethub.hf.co", adresse: "https://cas-bridge.xethub.hf.co/x",
                                                     was: "Datei", fragen: true)
        #expect(gefragt == [.modelleLaden] && pforte.erlaubnis(.modelleLaden) == .erlaubt)
        #expect(pforte.laufend == 1 && pforte.gesendet == 1 && pforte.protokoll.first?.ausgang == .laeuft)
        pforte.verbindungBeenden(id, .fertig)
        #expect(pforte.laufend == 0 && pforte.protokoll.first?.ausgang == .fertig)
        await #expect(throws: InternetFehler.falschesZiel("example.com")) {
            try await pforte.verbindungBeginnen(.modelleLaden, ziel: "example.com", adresse: "", was: "", fragen: true)
        }
        pforte.setzen(.modelleLaden, .verboten)
        await #expect(throws: InternetFehler.nichtErlaubt(.modelleLaden)) {
            try await pforte.verbindungBeginnen(.modelleLaden, ziel: "ollama.com", adresse: "", was: "", fragen: true)
        }
        #expect(pforte.protokoll.count == 1)
    }

    @Test("S-048 die Erlaubnis für Modelle laden übersteht einen Neustart")
    func speichern() {
        let text = Internetpforte.text([.modelleLaden: .erlaubt, .wetter: .verboten])
        #expect(text == "modelleLaden=erlaubt,wetter=verboten")
        #expect(Internetpforte.erlaubnisse(text) == [.modelleLaden: .erlaubt, .wetter: .verboten])
    }
}

private struct KeinNetz: Transport {
    func laden(_ url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) }
}

@Suite("S-050 Im Chat ausprobieren")
struct AusprobierenTests {
    @Test("S-050 Ollama und LM Studio antworten auf diesem Mac unter ihrem Anschluss")
    func adressen() {
        #expect(Ausprobieren.Programm(seitenID: "ollama")?.adresse == "http://127.0.0.1:11434")
        #expect(Ausprobieren.Programm(seitenID: "lmstudio")?.adresse == "http://127.0.0.1:1234")
        #expect(Ausprobieren.Programm(seitenID: "jan") == nil)
        #expect(Ausprobieren.Programm.lmStudio.art == .openAI && Ausprobieren.Programm.ollama.art == .ollama)
    }


    @Test("S-050 das Modell der Seite Modelle findet seinen Namen im Programm")
    func modellName() {
        let ollama = ["llama3.2:latest", "qwen3:0.6b", "probe:1b"]
        #expect(Ausprobieren.modellImProgramm(["qwen3:0.6b"], liste: ollama) == "qwen3:0.6b")
        #expect(Ausprobieren.modellImProgramm(["Qwen3:0.6B"], liste: ollama) == "qwen3:0.6b")
        #expect(Ausprobieren.modellImProgramm(["llama3.2"], liste: ollama) == "llama3.2:latest")
        #expect(Ausprobieren.modellImProgramm(["qwen3:8b"], liste: ollama) == nil)
        let lmStudio = ["unsloth/smollm2-135m-instruct-gguf", "qwen3-14b-q4_k_m"]
        #expect(Ausprobieren.modellImProgramm(["SmolLM2 135M", "unsloth/SmolLM2-135M-Instruct-GGUF"], liste: lmStudio)
                == "unsloth/smollm2-135m-instruct-gguf")
        #expect(Ausprobieren.modellImProgramm(["Qwen3 14B", "bartowski/Qwen3-14B-GGUF", "Qwen3-14B-Q4_K_M.gguf"], liste: lmStudio)
                == "qwen3-14b-q4_k_m")
        #expect(Ausprobieren.modellImProgramm(["SmolLM2-135M-Instruct-GGUF"], liste: ["lmstudio-community/SmolLM2-135M-Instruct-GGUF"])
                == "lmstudio-community/SmolLM2-135M-Instruct-GGUF")
        #expect(Ausprobieren.modellImProgramm([""], liste: ollama) == nil)
    }
}

/// S-050, aus der Prüfung: „Im Chat ausprobieren“ stellt nie ungefragt auf ein anderes Programm um.
struct AusprobierenZielTests {
    @Test func `S-050 ohne verbundenes Programm verbindet Mothership das richtige`() {
        #expect(Ausprobieren.ziel(eingetragen: "", art: .ollama, programmInAufgaben: false, fuer: .ollama) == .verbinden("http://127.0.0.1:11434"))
    }

    @Test func `S-050 dasselbe Programm bleibt unter seiner eigenen Adresse`() {
        #expect(Ausprobieren.ziel(eingetragen: "http://127.0.0.1:11435", art: .ollama, programmInAufgaben: true, fuer: .ollama)
                == .vorhanden("http://127.0.0.1:11435"))
        #expect(Ausprobieren.ziel(eingetragen: "http://localhost:1234", art: .openAI, programmInAufgaben: true, fuer: .lmStudio)
                == .vorhanden("http://localhost:1234"))
    }

    @Test func `S-050 ein anderes Programm mit Aufgaben wird nicht umgestellt`() {
        #expect(Ausprobieren.ziel(eingetragen: "http://127.0.0.1:1234", art: .openAI, programmInAufgaben: true, fuer: .ollama) == .anderesProgramm)
        #expect(Ausprobieren.ziel(eingetragen: "http://127.0.0.1:1337", art: .openAI, programmInAufgaben: true, fuer: .lmStudio) == .anderesProgramm)
    }

    @Test func `S-050 ein anderes Programm ohne Aufgaben darf wechseln`() {
        #expect(Ausprobieren.ziel(eingetragen: "http://127.0.0.1:1234", art: .openAI, programmInAufgaben: false, fuer: .ollama)
                == .verbinden("http://127.0.0.1:11434"))
    }
}
