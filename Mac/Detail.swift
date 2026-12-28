import Charts
import SwiftUI

struct Actions: View {
  @EnvironmentObject var m: Store
  let c: Container
  func ask(_ op: String) { m.ask(Action(op: op, id: c.id, name: c.name)) }
  var body: some View {
    if c.live {
      Button("Abrir Terminal") { m.terminal(c) }
      Button("Reiniciar…") { ask("restart") }
      Button("Detener…") { ask("stop") }
    } else if c.state == "exited" || c.state == "created" {
      Button("Iniciar") { ask("start") }
    }
    Divider()
    Button("Copiar identificador") { copyText(c.id) }
    Button("Eliminar contenedor…", role: .destructive) { ask("remove") }.disabled(
      c.live || c.state == "paused" || c.state == "restarting")
  }
}
struct Detail: View {
  @EnvironmentObject var m: Store
  let c: Container
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 14) {
        Image(systemName: c.glyph).font(.system(size: 28, weight: .medium)).symbolRenderingMode(
          .hierarchical
        ).foregroundStyle(Color.sea).frame(width: 52, height: 52).background(
          Color.sea.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
        VStack(alignment: .leading, spacing: 5) {
          Text(c.name).font(.system(size: 22, weight: .semibold)).lineLimit(1).minimumScaleFactor(
            0.74
          ).truncationMode(.middle).textSelection(.enabled)
          HStack(spacing: 6) {
            Circle().fill(c.color).frame(width: 8, height: 8)
            Text(c.title)
            Text("·")
            Text(c.image).lineLimit(1).truncationMode(.middle)
          }.font(.callout).foregroundStyle(.secondary)
        }
        Spacer(minLength: 4)
        HStack(spacing: 8) {
          if c.live {
            Button {
              m.terminal(c)
            } label: {
              Image(systemName: "terminal")
            }.help("Abrir Terminal (⇧⌘T)")
            Button {
              m.ask(Action(op: "restart", id: c.id, name: c.name))
            } label: {
              Image(systemName: "arrow.trianglehead.clockwise")
            }.help("Reiniciar contenedor")
            Button {
              m.ask(Action(op: "stop", id: c.id, name: c.name))
            } label: {
              Image(systemName: "stop.fill")
            }.help("Detener contenedor")
          } else if ["exited", "created"].contains(c.state) {
            Button("Iniciar", systemImage: "play.fill") {
              m.ask(Action(op: "start", id: c.id, name: c.name))
            }.buttonStyle(.borderedProminent)
          }
          Menu {
            Actions(c: c)
          } label: {
            Image(systemName: "ellipsis")
          }.fixedSize().menuIndicator(.hidden).help("Más acciones")
        }.controlSize(.large).fixedSize()
      }.padding(.top, 21).padding(.bottom, 18)
      Picker("Detalle", selection: $m.tab) {
        ForEach(Tab.allCases) { t in Text(t.rawValue).tag(t) }
      }.pickerStyle(.segmented).labelsHidden().fixedSize().padding(.bottom, 15)
      Divider()
      switch m.tab {
      case .overview: Overview(c: c)
      case .logs: LogPanel().id(c.id)
      case .files: Mounts(c: c)
      }
    }.padding(.horizontal, 24)
  }
}
struct Overview: View {
  @EnvironmentObject var m: Store
  let c: Container
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        if c.live {
          HStack {
            Text("Actividad").font(.headline)
            Spacer()
            let duration = Int(
              (m.history[c.id]?.last?.id ?? Date()).timeIntervalSince(
                m.history[c.id]?.first?.id ?? Date()))
            Text(
              duration < 3
                ? "Tomando muestras…" : duration < 115 ? "Últimos \(duration) s" : "Últimos 2 min"
            ).font(.callout).foregroundStyle(.secondary)
          }.padding(.top, 21)
          let points = m.history[c.id] ?? []
          HStack(alignment: .top, spacing: 22) {
            Plot(points: points, cpu: true, value: percent(c.stats?.cpu))
            Divider()
            Plot(points: points, cpu: false, value: c.stats.map { bytes($0.memory) } ?? "—")
          }.padding(.top, 14).padding(.bottom, 17)
          if let stats = c.stats {
            HStack(spacing: 16) {
              Label("\(stats.pids) procesos", systemImage: "cpu")
              Label(bytes(stats.rx), systemImage: "arrow.down").help("Datos recibidos")
              Label(bytes(stats.tx), systemImage: "arrow.up").help("Datos enviados")
              Spacer()
            }.font(.callout).monospacedDigit().foregroundStyle(.secondary).padding(.bottom, 18)
          }
          Divider()
        }
        Text("Conexiones").font(.headline).padding(.top, 19).padding(.bottom, 11)
        if c.ports.isEmpty { Text("Sin puertos publicados").foregroundStyle(.secondary) }
        ForEach(c.ports, id: \.self) { p in
          HStack(spacing: 9) {
            Image(systemName: "network").foregroundStyle(Color.sea)
            Text("localhost:\(String(p.host))").monospacedDigit().textSelection(.enabled)
            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
            Text("\(String(p.guest))/\(p.proto)").monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            Button {
              copyText("localhost:\(p.host)")
            } label: {
              Image(systemName: "doc.on.doc")
            }.help("Copiar dirección")
            if p.proto == "tcp" && ![3306, 5432, 6379, 27017, 22, 5672, 11211].contains(p.guest) {
              Button("Abrir", systemImage: "arrow.up.right.square") {
                let scheme = [443, 8443].contains(p.guest) ? "https" : "http"
                if let url = URL(string: "\(scheme)://localhost:\(p.host)") {
                  NSWorkspace.shared.open(url)
                }
              }
            }
          }.padding(.vertical, 3)
        }
        Divider().padding(.vertical, 18)
        Text("Detalles").font(.headline).padding(.bottom, 12)
        HStack(alignment: .top, spacing: 24) {
          VStack(alignment: .leading, spacing: 8) {
            Text("Identificador").font(.callout).foregroundStyle(.secondary)
            HStack {
              Text(String(c.id.prefix(12))).font(.system(.body, design: .monospaced)).textSelection(
                .enabled)
              Button {
                copyText(c.id)
              } label: {
                Image(systemName: "doc.on.doc")
              }.buttonStyle(.borderless).help("Copiar identificador completo")
            }
          }
          Spacer(minLength: 0)
          VStack(alignment: .leading, spacing: 8) {
            Text("Servicio").font(.callout).foregroundStyle(.secondary)
            Text(c.service.isEmpty ? "Independiente" : c.service).lineLimit(1).truncationMode(
              .middle
            ).textSelection(.enabled)
          }
          Spacer(minLength: 0)
          VStack(alignment: .leading, spacing: 8) {
            Text("Creado").font(.callout).foregroundStyle(.secondary)
            Text(
              Date(timeIntervalSince1970: Double(c.created)).formatted(
                date: .abbreviated, time: .shortened)
            ).lineLimit(1).minimumScaleFactor(0.85)
          }
        }
      }.padding(.bottom, 23).padding(.trailing, 4)
    }
  }
}
struct Plot: View {
  let points: [Point]
  let cpu: Bool
  let value: String
  var shade: Color { cpu ? .sea : .indigo }
  var values: [Point] { points.filter { !cpu || $0.cpu != nil } }
  func measure(_ p: Point) -> Double { cpu ? p.cpu ?? 0 : Double(p.memory) / 1_048_576 }
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 6) {
        Image(systemName: cpu ? "cpu" : "memorychip").foregroundStyle(shade)
        Text(cpu ? "CPU" : "Memoria").fontWeight(.medium)
        Spacer()
      }
      Text(value).font(.system(size: 24, weight: .medium, design: .rounded)).monospacedDigit()
        .contentTransition(.numericText())
      let end = points.last?.id ?? Date()
      let start = points.first?.id ?? end
      let maxY = max(cpu ? 1.0 : 32.0, (values.map(measure).max() ?? 0) * 1.18)
      Chart(values) { p in
        AreaMark(x: .value("Hora", p.id), y: .value("Uso", measure(p))).foregroundStyle(
          LinearGradient(
            colors: [shade.opacity(0.24), shade.opacity(0.02)], startPoint: .top, endPoint: .bottom)
        )
        LineMark(x: .value("Hora", p.id), y: .value("Uso", measure(p))).foregroundStyle(shade)
          .lineStyle(StrokeStyle(lineWidth: 1.8, lineJoin: .round))
        if p.id == values.last?.id {
          PointMark(x: .value("Hora", p.id), y: .value("Uso", measure(p))).symbolSize(22)
            .foregroundStyle(shade)
        }
      }.chartXScale(domain: min(start, end.addingTimeInterval(-9))...end).chartYScale(
        domain: 0...maxY
      )
      .chartXAxis(.hidden).chartYAxis {
        AxisMarks(values: [0, maxY / 2, maxY]) { _ in
          AxisGridLine(stroke: StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(
            .secondary.opacity(0.4))
        }
      }
      .frame(height: 81).padding(.trailing, 4).padding(.top, 3)
    }.frame(maxWidth: .infinity)
  }
}
struct Mounts: View {
  let c: Container
  var body: some View {
    if c.mounts.isEmpty {
      ContentUnavailableView("Sin montajes", systemImage: "externaldrive")
    } else {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(c.mounts, id: \.self) { v in
            HStack(spacing: 12) {
              Image(systemName: "externaldrive").font(.title2).foregroundStyle(Color.sea)
              VStack(alignment: .leading, spacing: 5) {
                Text(v.from).fontWeight(.medium).textSelection(.enabled)
                Text(v.to).foregroundStyle(.secondary).textSelection(.enabled)
              }
              Spacer()
              Button {
                copyText(v.to)
              } label: {
                Image(systemName: "doc.on.doc")
              }.help("Copiar ruta del contenedor")
            }.padding(.vertical, 16)
            Divider()
          }
        }
      }
    }
  }
}
struct LogPanel: View {
  @EnvironmentObject var m: Store
  @State var q = ""
  var filtered: [String] {
    q.isEmpty ? m.logs : m.logs.filter { $0.localizedCaseInsensitiveContains(q) }
  }
  var body: some View {
    VStack(spacing: 12) {
      HStack {
        TextField("Filtrar registros", text: $q).textFieldStyle(.roundedBorder)
        Toggle("Seguir", isOn: $m.follow).toggleStyle(.switch).controlSize(.small).onChange(
          of: m.follow
        ) { if m.follow { Task { await m.readLogs() } } }
        Button {
          copyText(filtered.joined(separator: "\n"))
        } label: {
          Image(systemName: "doc.on.doc")
        }.disabled(filtered.isEmpty).help("Copiar registros visibles")
      }
      if let e = m.logError { Text(e).foregroundStyle(.red).textSelection(.enabled) }
      if filtered.isEmpty {
        ContentUnavailableView(
          q.isEmpty ? "Sin registros" : "Sin coincidencias", systemImage: "text.alignleft")
      } else {
        ScrollViewReader { proxy in
          ScrollView([.vertical, .horizontal]) {
            VStack(alignment: .leading, spacing: 0) {
              Text(filtered.joined(separator: "\n")).font(.system(size: 12, design: .monospaced))
                .lineSpacing(4).textSelection(.enabled).fixedSize()
              Color.clear.frame(height: 3).id("end")
            }.padding(12)
          }.background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
            .onAppear { if m.follow { proxy.scrollTo("end", anchor: .bottomLeading) } }
            .onChange(of: filtered) {
              if m.follow { proxy.scrollTo("end", anchor: .bottomLeading) }
            }
        }
      }
      HStack {
        Text("\(filtered.count) líneas · UTC")
        Spacer()
        Text("Últimas 250 líneas")
      }.font(.caption).foregroundStyle(.secondary)
    }.padding(.vertical, 15).task { await m.readLogs() }
  }
}
struct Library: View {
  @State private var unused = false
  @State private var review = false
  var candidates: [Item] { m.items.filter { $0.uses == 0 && (m.page == .volumes || $0.dangling) } }

  @EnvironmentObject var m: Store
  var visible: [Item] {
    m.items.filter {
      (!unused || $0.uses == 0)
        && (m.query.isEmpty
          || ($0.name + " " + $0.detail).localizedCaseInsensitiveContains(m.query))
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text(m.page.rawValue).font(.title.weight(.semibold))
        Spacer()
        Toggle("Sin uso", isOn: $unused).toggleStyle(.button)
        Button("Limpiar…", systemImage: "sparkles") { review = true }.disabled(candidates.isEmpty)
          .help(m.page == .volumes ? "Revisar volúmenes sin uso" : "Revisar imágenes sin etiqueta")
        Search(query: $m.query, hint: "Buscar").frame(width: 215)
      }
      HStack {
        Text("Nombre")
        Spacer()
        Text("Tamaño").frame(width: 110, alignment: .trailing)
        Text("Uso").frame(width: 130)
        Color.clear.frame(width: 38, height: 1)
      }.font(.callout.weight(.medium)).foregroundStyle(.secondary)
      Divider()
      if visible.isEmpty {
        if m.loadingItems {
          ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ContentUnavailableView(
            m.query.isEmpty ? "Sin recursos" : "Sin coincidencias", systemImage: m.page.icon)
        }
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(visible) { item in
              HStack {
                Image(systemName: m.page.icon).font(.title2).foregroundStyle(Color.sea).frame(
                  width: 34)
                VStack(alignment: .leading, spacing: 4) {
                  Text(item.name).fontWeight(.medium).textSelection(.enabled)
                  Text(item.detail).font(.callout).foregroundStyle(.secondary).textSelection(
                    .enabled)
                }
                Spacer()
                Text(bytes(item.size)).monospacedDigit().frame(width: 110, alignment: .trailing)
                Text(
                  item.uses == 0
                    ? "Sin uso"
                    : item.uses < 0
                      ? "Desconocido"
                      : item.uses == 1 ? "1 contenedor" : "\(item.uses) contenedores"
                ).foregroundStyle(item.uses > 0 ? Color.sea : Color.secondary).frame(width: 130)
                Button {
                  m.ask(
                    Action(
                      op: m.page == .images ? "removeImage" : "removeVolume", id: item.id,
                      name: item.name))
                } label: {
                  Image(systemName: "trash")
                }.frame(width: 38).disabled(item.uses != 0).help(
                  item.uses == 0 ? "Eliminar…" : "No se puede eliminar un recurso en uso")
              }.padding(.vertical, 12)
              Divider()
            }
          }
        }
      }
    }.padding(24).background(Color.ink)
      .onChange(of: m.page) { unused = false }
      .sheet(isPresented: $review) { Review(items: candidates, volumes: m.page == .volumes) }

  }
}

struct Review: View {
  let items: [Item]
  let volumes: Bool
  @EnvironmentObject var m: Store
  @Environment(\.dismiss) var dismiss
  @State private var selection = Set<String>()
  @State private var confirm = false
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      Text(volumes ? "Volúmenes sin uso" : "Imágenes sin etiqueta").font(.title2.weight(.semibold))
      Text(
        volumes
          ? "Estos volúmenes no tienen contenedores asociados. Podrían contener datos importantes."
          : "Selecciona las imágenes sin etiqueta que quieras eliminar."
      ).foregroundStyle(.secondary)
      List(items) { v in
        Toggle(
          isOn: Binding(
            get: { selection.contains(v.id) },
            set: { if $0 { selection.insert(v.id) } else { selection.remove(v.id) } })
        ) {
          HStack {
            Text(volumes ? v.name : v.detail).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(bytes(v.size)).foregroundStyle(.secondary)
          }
        }
      }.frame(height: 185)
      HStack {
        Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("Eliminar selección (\(selection.count))…", role: .destructive) { confirm = true }
          .disabled(selection.isEmpty)
      }
    }.padding(24).frame(width: 495)
      .alert("¿Eliminar los recursos seleccionados?", isPresented: $confirm) {
        Button("Cancelar", role: .cancel) {}
        Button("Eliminar", role: .destructive) {
          let ids = items.map(\.id).filter { selection.contains($0) }
          dismiss()
          m.clean(ids, volumes: volumes)
        }
      } message: {
        Text("Esta acción no se puede deshacer.")
      }
  }
}
