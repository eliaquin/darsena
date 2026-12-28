import AppKit
import SwiftUI

extension Color {
  static let sea = Color(
    nsColor: NSColor(
      name: nil,
      dynamicProvider: { ap in
        ap.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
          ? NSColor(srgbRed: 0.27, green: 0.84, blue: 0.8, alpha: 1)
          : NSColor(srgbRed: 0.0, green: 0.42, blue: 0.43, alpha: 1)
      }))
  static let ink = Color(nsColor: .textBackgroundColor)
}
final class Delegate: NSObject, NSApplicationDelegate {
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !flag {
      sender.windows.first { $0.identifier?.rawValue == "main" }?.makeKeyAndOrderFront(nil)
    }
    return true
  }
}
@main
struct DarsenaApp: App {
  @NSApplicationDelegateAdaptor(Delegate.self) var delegate
  @StateObject private var store = Store()
  @AppStorage("DarsenaTheme") private var theme = "system"
  var scheme: ColorScheme? { theme == "dark" ? .dark : theme == "light" ? .light : nil }
  var body: some Scene {
    Window("Dársena", id: "main") {
      Root().environmentObject(store).tint(.sea).preferredColorScheme(scheme)
        .frame(minWidth: 870, minHeight: 580)
        .task {
          store.refresh()
          while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: store.visible ? 3_000_000_000 : 5_000_000_000)
            if Task.isCancelled { break }
            if store.visible || store.menuOpen { await store.update() }
          }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) {
          n in
          if let w = n.object as? NSWindow, w.title == "Dársena" {
            w.identifier = NSUserInterfaceItemIdentifier("main")
            if Date().timeIntervalSince(store.updated ?? .distantPast) > 2 {
              store.refresh()
            }
          }
        }
    }
    .defaultSize(width: 1040, height: 705)
    .windowResizability(.contentMinSize)
    .commands {
      CommandGroup(replacing: .newItem) {}
      CommandGroup(after: .toolbar) {
        Menu("Apariencia") {
          Picker("Apariencia", selection: $theme) {
            Text("Automática").tag("system")
            Text("Clara").tag("light")
            Text("Oscura").tag("dark")
          }.pickerStyle(.inline)
        }
      }
      CommandMenu("Dársena local") {
        Button("Actualizar") { store.refresh() }.keyboardShortcut("r")
        Button("Buscar") { store.showSearch.toggle() }.keyboardShortcut("f")
        Divider()
        ForEach(Array(Page.allCases.enumerated()), id: \.element) { idx, p in
          Button(p.rawValue) { store.page = p }.keyboardShortcut(
            KeyEquivalent(Character(String(idx + 1))))
        }
        Divider()
        Button("Ver registros") {
          store.page = .containers
          store.tab = .logs
        }.keyboardShortcut("l").disabled(store.selected == nil)
        Button("Abrir Terminal") { if let c = store.current { store.terminal(c) } }
          .keyboardShortcut("t", modifiers: [.command, .shift]).disabled(
            store.current?.live != true)
      }
    }
    MenuBarExtra("Dársena", systemImage: "ferry") {
      Tray().environmentObject(store).tint(.sea).preferredColorScheme(scheme)
    }.menuBarExtraStyle(.window)
  }
}
struct Tray: View {
  @EnvironmentObject var m: Store
  @Environment(\.openWindow) var openWindow
  func show() {
    openWindow(id: "main")
    NSApp.activate(ignoringOtherApps: true)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      HStack {
        Label("Dársena", systemImage: "ferry.fill").font(.headline)
        Spacer()
        Text(m.online ? "Colima activo" : "Sin conexión").foregroundStyle(.secondary)
      }
      Divider()
      if m.rows.isEmpty {
        Text(m.online ? "Sin contenedores" : "Perfil default").foregroundStyle(.secondary)
      }
      ForEach(m.rows.prefix(8)) { c in
        Button {
          m.page = .containers
          m.query = ""
          m.selected = c.id
          show()
        } label: {
          HStack {
            Circle().fill(c.color).frame(width: 8, height: 8)
            Text(c.name).lineLimit(1)
            Spacer()
            Text(c.stats.map { bytes($0.memory) } ?? c.title).font(.caption).foregroundStyle(
              .secondary)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      Divider()
      HStack {
        Button("Abrir Dársena") { show() }.keyboardShortcut(.defaultAction)
        Spacer()
        Button("Salir") { NSApp.terminate(nil) }
      }
    }.padding(16).frame(width: 320).onAppear {
      m.menuOpen = true
      m.refresh()
    }.onDisappear { m.menuOpen = false }
  }
}
struct Root: View {
  @EnvironmentObject var m: Store
  var body: some View {
    VStack(spacing: 0) {
      if let busy = m.busy {
        HStack {
          ProgressView().controlSize(.small)
          Text("\(busy.label) · \(busy.name)")
        }.padding(9)
        Divider()
      }
      if let issue = m.error {
        ContentUnavailableView {
          Label("Docker no responde", systemImage: "antenna.radiowaves.left.and.right.slash")
        } description: {
          Text(issue)
        } actions: {
          Button("Reintentar") { m.refresh() }
        }
      } else if m.profile == nil {
        ProgressView("Conectando con Colima…").frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if !m.online {
        ContentUnavailableView {
          Label("Colima está detenido", systemImage: "power")
        } description: {
          Text("Inicia el perfil default para ver tus proyectos.")
        } actions: {
          Button("Iniciar Colima") { m.ask(Action(op: "on", id: "", name: "Colima")) }.buttonStyle(
            .borderedProminent)
        }
      } else if m.page == .containers {
        HSplitView {
          Sidebar().frame(minWidth: 250, idealWidth: 280, maxWidth: 306)
          Group {
            if let c = m.current {
              Detail(c: c).id(c.id)
            } else if !m.query.isEmpty {
              ContentUnavailableView(
                "Sin coincidencias", systemImage: "magnifyingglass",
                description: Text("Prueba con otro nombre de proyecto, servicio o imagen."))
            } else {
              ContentUnavailableView(
                "Sin contenedores", systemImage: "shippingbox",
                description: Text("Cuando inicies un servicio en Colima, aparecerá aquí."))
            }
          }
          .frame(minWidth: 565, maxWidth: .infinity, maxHeight: .infinity).background(Color.ink)
        }
      } else {
        Library()
      }
      Divider()
      HStack(spacing: 7) {
        Circle().fill(m.online ? .green : Color.secondary).frame(width: 7, height: 7)
        Text(m.online ? "Colima · default" : "Colima").fontWeight(.medium)
        if let p = m.profile {
          Text(
            "·   \(p.cpus) CPU   ·   \(p.memory/1_073_741_824) GiB RAM   ·   \(p.disk/1_073_741_824) GiB de disco"
          ).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer()
        if let d = m.updated {
          Text("Actualizado \(d.formatted(date:.omitted,time:.standard))").foregroundStyle(
            .secondary
          ).monospacedDigit()
        }
        Menu {
          if m.profile?.running == true {
            Button("Reiniciar Colima…") { m.ask(Action(op: "reboot", id: "", name: "Colima")) }
            Button("Detener Colima…") { m.ask(Action(op: "off", id: "", name: "Colima")) }
          } else {
            Button("Iniciar Colima") { m.ask(Action(op: "on", id: "", name: "Colima")) }
          }
        } label: {
          Image(systemName: "power")
        }.fixedSize().menuStyle(.borderlessButton).help("Controlar Colima")
      }.font(.callout).padding(.horizontal, 16).frame(height: 36)
    }.disabled(m.busy != nil)
      .onChange(of: m.query) { if m.page == .containers { m.reconcile() } }
      .toolbar {
        ToolbarItem(placement: .principal) {
          Picker("Sección", selection: $m.page) {
            ForEach(Page.allCases) { p in Text(p.rawValue).tag(p) }
          }.pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        ToolbarItem(placement: .primaryAction) {
          Button {
            m.refresh()
          } label: {
            Label("Actualizar", systemImage: "arrow.clockwise")
          }.help("Actualizar (⌘R)").disabled(m.busy != nil)
        }
      }
      .alert(item: $m.pending) { a in
        Alert(
          title: Text("¿\(a.label) \(a.name)?"), message: Text(a.body),
          primaryButton: .destructive(Text(a.label)) { m.execute(a) },
          secondaryButton: .cancel(Text("Cancelar")))
      }
      .alert(
        "No se pudo completar la operación",
        isPresented: Binding(get: { m.failure != nil }, set: { if !$0 { m.failure = nil } })
      ) {
        Button("Aceptar") { m.failure = nil }
      } message: {
        Text(m.failure ?? "")
      }
      .background(WindowReader())
  }
}
struct WindowReader: NSViewRepresentable {
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    DispatchQueue.main.async {
      if let w = view.window {
        w.identifier = NSUserInterfaceItemIdentifier("main")
        w.isReleasedWhenClosed = false
      }
    }
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {}
}
struct Search: View {
  @Binding var query: String
  let hint: String
  @EnvironmentObject var m: Store
  @FocusState var focused: Bool
  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(hint, text: $query).textFieldStyle(.plain).focused($focused)
      if !query.isEmpty {
        Button {
          query = ""
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }.buttonStyle(.plain).help("Borrar búsqueda")
      }
    }.padding(.horizontal, 9).frame(height: 30).background(
      .quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8)
    ).overlay(
      RoundedRectangle(cornerRadius: 8).stroke(focused ? Color.sea : Color.clear, lineWidth: 1.5)
    ).onChange(of: m.showSearch) { focused = true }
  }
}
struct Sidebar: View {
  @EnvironmentObject var m: Store
  @State private var collapsed = Set<String>()
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("Proyectos").font(.title2.weight(.semibold))
        Spacer()
        Text(m.running == 1 ? "1 activo" : "\(m.running) activos").font(.callout).foregroundStyle(
          .secondary)
      }.padding(.bottom, 12).padding(.top, 20).padding(.horizontal, 17)
      Search(query: $m.query, hint: "Buscar contenedores").padding(.horizontal, 15).padding(
        .bottom, 10)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 3) {
          ForEach(m.groups, id: \.self) { group in
            let children = m.filtered.filter { $0.group == group }
            let hidden = collapsed.contains(group) && m.query.isEmpty
            Button {
              if hidden { collapsed.remove(group) } else { collapsed.insert(group) }
            } label: {
              HStack(spacing: 7) {
                Image(systemName: hidden ? "chevron.right" : "chevron.down").font(
                  .system(size: 10, weight: .bold)
                ).frame(width: 10)
                Image(systemName: "folder.fill").symbolRenderingMode(.hierarchical).foregroundStyle(
                  Color.sea
                ).font(.callout)
                Text(group).lineLimit(1).fontWeight(.semibold)
                Spacer()
                Text("\(children.count)").font(.caption).monospacedDigit()
              }.foregroundStyle(.secondary).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 9).padding(.top, 14).padding(.bottom, 6)
            if !hidden {
              ForEach(children) { c in
                let chosen = m.selected == c.id
                Button {
                  m.selected = c.id
                } label: {
                  HStack(spacing: 10) {
                    Image(systemName: c.glyph).font(.system(size: 19, weight: .medium)).frame(
                      width: 23
                    ).foregroundStyle(chosen ? Color.white : Color.sea)
                    VStack(alignment: .leading, spacing: 4) {
                      Text(c.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        .truncationMode(.middle)
                      Text(c.image).font(.callout).lineLimit(1).foregroundStyle(
                        chosen ? Color.white.opacity(0.9) : Color.secondary)
                    }
                    Spacer(minLength: 2)
                    Circle().fill(c.color).frame(width: 8, height: 8).overlay(
                      Circle().stroke(chosen ? Color.white.opacity(0.7) : Color.clear)
                    ).help(c.title)
                  }.foregroundStyle(chosen ? Color.white : Color.primary).padding(.horizontal, 11)
                    .frame(height: 57).background(
                      chosen
                        ? Color(nsColor: .init(srgbRed: 0.015, green: 0.405, blue: 0.43, alpha: 1))
                        : Color.clear, in: RoundedRectangle(cornerRadius: 10)
                    ).contentShape(Rectangle())
                }.buttonStyle(.plain).contextMenu { Actions(c: c) }.accessibilityLabel(
                  c.name + ", " + c.title)
              }
            }
          }
          if !m.query.isEmpty && m.filtered.isEmpty {
            Text("Sin coincidencias").foregroundStyle(.secondary).padding()
          }
        }.padding(.horizontal, 10)
      }
      Spacer(minLength: 0)
      HStack {
        Image(systemName: "square.stack.3d.up").foregroundStyle(Color.sea)
        Text("Memoria de contenedores").lineLimit(1).minimumScaleFactor(0.8)
        Spacer()
      }.font(.callout.weight(.medium))
        .padding(.horizontal, 17).padding(.bottom, 6)
      let total = m.rows.compactMap { $0.stats?.memory }.reduce(0, +)
      let limit = m.profile?.memory ?? 0
      ProgressView(value: Double(min(limit, total)), total: Double(max(1, limit))).tint(.sea)
        .padding(.horizontal, 17)
      Text("\(bytes(total)) de \(limit/1_073_741_824) GiB").monospacedDigit().foregroundStyle(
        .secondary
      ).font(.caption).padding(.horizontal, 17).padding(.top, 4).padding(.bottom, 17)
    }.background(Color.sea.opacity(0.048))
  }
}
