import SwiftUI

struct ContentView: View {
    @State private var days = 7
    @State private var records: [DayRecord] = []
    @State private var files: [URL] = []
    @State private var status: String?
    @State private var error: String?
    @State private var loading = false
    private let reader = HealthReader()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Periodo", selection: $days) {
                        Text("Oggi").tag(1)
                        Text("7 giorni").tag(7)
                        Text("30 giorni").tag(30)
                        Text("90 giorni").tag(90)
                    }
                    .pickerStyle(.segmented)
                    Button {
                        Task { await load() }
                    } label: {
                        HStack {
                            Text("Leggi da Salute").bold()
                            Spacer()
                            if loading { ProgressView() }
                        }
                    }
                    .disabled(loading)
                    if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
                    if let error { Text(error).foregroundStyle(.red) }
                    if !files.isEmpty && !loading {
                        ShareLink(items: files) {
                            Label("Esporta CSV e JSON", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                if !records.isEmpty {
                    Section("Giorni") {
                        ForEach(Array(records.reversed())) { r in
                            NavigationLink {
                                DayDetail(record: r)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                                    Text(summary(r)).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Forma Ponte")
        }
    }

    private func load() async {
        loading = true
        error = nil
        defer { loading = false; status = nil }
        do {
            let r = try await reader.read(days: days) { s in status = s }
            records = r
            files = try Exporter.write(r)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func summary(_ r: DayRecord) -> String {
        var parts: [String] = []
        if let m = r.values["sonno_totale_min"] { parts.append("Sonno \(Int(m) / 60)h\(String(format: "%02d", Int(m) % 60))") }
        if let v = r.values["vfc_rmssd_ms"] { parts.append("VFC \(Int(v.rounded())) ms") }
        if let v = r.values["fc_min5_notte"] { parts.append("FC min \(Int(v.rounded()))") }
        if let t = r.texts["all_tipi"] { parts.append(t) }
        return parts.isEmpty ? "Nessun dato notturno" : parts.joined(separator: " · ")
    }
}

struct DayDetail: View {
    let record: DayRecord

    var body: some View {
        List {
            ForEach(Area.allCases, id: \.self) { area in
                let cols = Catalog.allColumns.filter { $0.area == area && hasValue($0) }
                if !cols.isEmpty {
                    Section(area.rawValue) {
                        ForEach(cols) { c in
                            HStack {
                                Text(c.label)
                                Spacer()
                                Text(display(c)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(record.date.formatted(date: .abbreviated, time: .omitted))
    }

    private func hasValue(_ c: Column) -> Bool {
        c.isText ? record.texts[c.key] != nil : record.values[c.key] != nil
    }

    private func display(_ c: Column) -> String {
        if c.isText { return record.texts[c.key] ?? "—" }
        guard let v = record.values[c.key] else { return "—" }
        let n = String(format: "%.\(c.decimals)f", v)
        return c.unit.isEmpty ? n : "\(n) \(c.unit)"
    }
}
