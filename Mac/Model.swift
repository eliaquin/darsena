import AppKit
import SwiftUI

struct Profile: Decodable {
  let running: Bool
  let cpus, memory, disk: Int
  let arch: String
}
struct Stats: Decodable {
  let cpu: Double?
  let memory, limit, rx, tx, pids: Int
}
struct Port: Decodable, Hashable {
  let host, guest: Int
  let proto: String
}
struct Mount: Decodable, Hashable { let from, to: String }
struct Container: Decodable, Identifiable {
  let id, name, project, service, state, status, image: String
  let created: Int
  let ports: [Port]
  let mounts: [Mount]
  let stats: Stats?
  var live: Bool { state == "running" }
  var group: String { project.isEmpty ? "Sin proyecto" : project }
  var title: String {
    switch state {
    case "running":
      return status.contains("(unhealthy)")
        ? "Con errores" : status.contains("starting") ? "Iniciando" : "En ejecución"
    case "paused": return "En pausa"
    case "created": return "Creado"
    case "restarting": return "Reiniciando"
    case "dead": return "Error"
    default: return "Detenido"
    }
  }
  var color: Color {
    if status.contains("unhealthy") || state == "dead" { return .red }
    if state == "paused" || state == "restarting" || status.contains("starting") { return .orange }
    return live ? .green : .secondary
  }
  var glyph: String {
    ["mysql", "postgres", "mongo", "redis", "mariadb"].contains(where: image.lowercased().contains)
      ? "cylinder.split.1x2" : "shippingbox"
  }
}
struct Item: Decodable, Identifiable {
  let id, name, detail: String
  let size, uses: Int
  let dangling: Bool
}
struct Point: Identifiable {
  let id: Date
  let cpu: Double?
  let memory: Int
}
enum Page: String, CaseIterable, Identifiable {
  case containers = "Contenedores"
  case images = "Imágenes"
  case volumes = "Volúmenes"
  var id: Self { self }
  var op: String { self == .images ? "images" : "volumes" }
  var icon: String {
    switch self {
    case .containers: "shippingbox"
    case .images: "square.stack.3d.up"
    case .volumes: "externaldrive"
    }
  }
}
enum Tab: String, CaseIterable, Identifiable {
  case overview = "Resumen"
  case logs = "Registros"
  case files = "Montajes"
  var id: Self { self }
}
struct Action: Identifiable {
  let op, id, name: String
  var label: String {
    switch op {
    case "stop", "off": "Detener"
    case "reboot", "restart": "Reiniciar"
    case "on", "start": "Iniciar"
    default: "Eliminar"
    }
  }
  var destructive: Bool { op.hasPrefix("remove") }
  var vm: Bool { ["on", "off", "reboot"].contains(op) }
  var body: String {
    switch op {
    case "removeVolume":
      return "Se perderán los datos de este volumen. Esta acción no se puede deshacer."
    case "removeImage":
      return "Se eliminará la imagen local. Podrás volver a descargarla si está publicada."
    case "remove":
      return "Se perderán los cambios internos del contenedor. Se conservarán sus volúmenes."
    case "off", "reboot":
      return "Se interrumpirán todos los servicios del perfil default de Colima."
    default: return "El servicio dejará de estar disponible durante la operación."
    }
  }
}
struct Reply<T: Decodable>: Decodable {
  let data: T?
  let error: String?
}
struct Problem: LocalizedError {
  let errorDescription: String?
  init(_ s: String) { errorDescription = s }
}
func api<T: Decodable>(_ op: String, _ id: String = "", as type: T.Type) async throws -> T {
  try await Task.detached(priority: .utility) {
    guard let p = ds_request(op, id) else { throw Problem("No se recibió respuesta de Docker.") }
    defer { ds_free(p) }
    let reply = try JSONDecoder().decode(Reply<T>.self, from: Data(bytes: p, count: strlen(p)))
    guard let result = reply.data else {
      throw Problem(reply.error ?? "Respuesta incompleta de Docker.")
    }
    return result
  }.value
}
func bytes(_ n: Int) -> String {
  if n < 0 { return "—" }
  let a = Double(n)
  if n >= 1_073_741_824 { return String(format: "%.2f GiB", a / 1_073_741_824) }
  if n >= 1_048_576 { return String(format: "%.1f MiB", a / 1_048_576) }
  if n >= 1024 { return String(format: "%.1f KiB", a / 1024) }
  return "\(n) B"
}
func percent(_ n: Double?) -> String { n.map { String(format: "%.1f %%", $0) } ?? "—" }
func copyText(_ t: String) {
  NSPasteboard.general.clearContents()
  NSPasteboard.general.setString(t, forType: .string)
}
@MainActor
final class Store: ObservableObject {
  @Published var profile: Profile?
  @Published var rows: [Container] = []
  @Published var selected: String? {
    didSet {
      if selected != oldValue {
        logs = []
        logError = nil
        follow = true
      }
    }
  }
  @Published var page: Page = .containers {
    didSet {
      if oldValue != page {
        query = ""
        items = []
        storageDate = .distantPast
        refresh()
      }
    }
  }
  @Published var tab: Tab = .overview
  @Published var query = ""
  @Published var items: [Item] = []
  @Published var logs: [String] = []
  @Published var follow = true
  @Published var logError: String?
  @Published var error: String?
  @Published var failure: String?
  @Published var pending: Action?
  @Published var busy: Action?
  @Published var updated: Date?
  @Published var menuOpen = false
  @Published var loadingItems = false
  @Published var refreshing = false
  @Published var showSearch = false
  var history = [String: [Point]]()
  var current: Container? { rows.first { $0.id == selected } }
  var running: Int { rows.filter(\.live).count }
  var groups: [String] { Array(Set(filtered.map(\.group))).sorted() }
  var filtered: [Container] {
    rows.filter {
      query.isEmpty
        || [$0.name, $0.project, $0.image, $0.service].joined(separator: " ")
          .localizedCaseInsensitiveContains(query)
    }
  }
  func reconcile() {
    let results = page == .containers ? filtered : rows
    if !results.contains(where: { $0.id == selected }) {
      let next = (results.first(where: { $0.live }) ?? results.first)?.id
      if next != selected { selected = next }
    }
  }
  var online: Bool { profile?.running == true && error == nil }
  var visible: Bool {
    NSApp.windows.contains {
      $0.identifier?.rawValue == "main" && $0.isVisible && !$0.isMiniaturized
        && $0.occlusionState.contains(.visible)
    }
  }
  private var profileDate = Date.distantPast, storageDate = Date.distantPast
  private var queued = false, fetchingLogs = false
  func refresh() {
    if refreshing {
      queued = true
      return
    }
    Task { await update(force: true) }
  }
  func update(force: Bool = false) async {
    guard !refreshing, busy == nil else { return }
    refreshing = true
    defer {
      refreshing = false
      if queued {
        queued = false
        refresh()
      }
    }
    do {
      if force || profile == nil || Date().timeIntervalSince(profileDate) > 15 {
        profile = try await api("profile", as: Profile.self)
        profileDate = Date()
      }
      guard profile?.running == true else {
        rows = []
        history = [:]
        items = []
        error = nil
        updated = Date()
        return
      }
      let list = try await api("snapshot", as: [Container].self)
      let now = Date()
      history = history.filter { key, _ in list.contains { $0.id == key && $0.live } }
      for c in list {
        if let stat = c.stats {
          var pts = history[c.id, default: []].filter { now.timeIntervalSince($0.id) < 120 }
          if let last = pts.last, now.timeIntervalSince(last.id) > 15 { pts = [] }
          pts.append(Point(id: now, cpu: stat.cpu, memory: stat.memory))
          history[c.id] = Array(pts.suffix(65))
        }
      }
      rows = list
      updated = now
      error = nil
      reconcile()
      let target = page
      if target != .containers && (force || now.timeIntervalSince(storageDate) > 30) {
        loadingItems = true
        defer { loadingItems = false }
        do {
          let result = try await api(target.op, as: [Item].self)
          if page == target {
            items = result
            storageDate = Date()
          }
        } catch {
          if page == target {
            self.failure = error.localizedDescription
            storageDate = Date()
          }
        }
      }
      if page == .containers && tab == .logs && visible && (follow || force) { await readLogs() }
    } catch {
      self.error = error.localizedDescription
      profileDate = .distantPast
    }
  }
  func readLogs() async {
    guard let id = selected, !fetchingLogs else { return }
    fetchingLogs = true
    defer {
      fetchingLogs = false
      if selected != id && tab == .logs { Task { await readLogs() } }
    }
    do {
      let lines = try await api("logs", id, as: [String].self)
      if selected == id {
        logs = lines
        logError = nil
      }
    } catch { if selected == id { logError = error.localizedDescription } }
  }
  func ask(_ a: Action) { if a.op == "on" || a.op == "start" { execute(a) } else { pending = a } }
  func execute(_ a: Action) {
    guard busy == nil else { return }
    busy = a
    Task {
      do { _ = try await api(a.op, a.id, as: Bool.self) } catch {
        self.failure = error.localizedDescription
      }
      busy = nil
      profileDate = .distantPast
      storageDate = .distantPast
      refresh()
    }
  }
  func clean(_ ids: [String], volumes: Bool) {
    guard busy == nil else { return }
    let op = volumes ? "removeVolume" : "removeImage"
    busy = Action(op: op, id: "batch", name: "\(ids.count) recursos")
    Task {
      var errors = [String]()
      for id in ids {
        do { _ = try await api(op, id, as: Bool.self) } catch {
          errors.append(error.localizedDescription)
        }
      }
      if !errors.isEmpty { failure = errors.joined(separator: "\n") }
      busy = nil
      storageDate = .distantPast
      refresh()
    }
  }
  func terminal(_ c: Container) {
    guard c.id.count == 64, c.id.allSatisfy({ $0.isHexDigit }) else { return }
    let command = "/opt/homebrew/bin/docker --context colima exec -it " + c.id + " /bin/sh"
    let script = "tell application \"Terminal\"\nactivate\ndo script \"" + command + "\"\nend tell"
    var err: NSDictionary?
    NSAppleScript(source: script)?.executeAndReturnError(&err)
    if err != nil {
      copyText(command)
      failure = "No se pudo abrir Terminal. Copiamos el comando para que puedas pegarlo allí."
    }
  }
}
