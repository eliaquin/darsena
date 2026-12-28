mod engine;
use engine::{get, request};
use serde_json::{Value, json};
use std::{
    collections::{BTreeSet, HashMap},
    ffi::{CStr, CString, c_char},
    process::Command,
    sync::{LazyLock, Mutex},
};
type R = Result<Value, String>;
fn s(v: &Value) -> &str {
    v.as_str().unwrap_or("")
}
fn num(v: &Value) -> u64 {
    v.as_u64().unwrap_or(0)
}
fn arr(v: &Value) -> &[Value] {
    v.as_array().map(Vec::as_slice).unwrap_or(&[])
}
fn hex_id(id: &str) -> bool {
    id.len() == 64 && id.bytes().all(|b| b.is_ascii_hexdigit())
}
fn volume_name(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 255
        && id.as_bytes()[0].is_ascii_alphanumeric()
        && id
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"_.-".contains(&c))
}
fn colima(args: &[&str]) -> Result<String, String> {
    let out = Command::new("/opt/homebrew/bin/colima")
        .env(
            "PATH",
            "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
        )
        .env_remove("COLIMA_PROFILE")
        .env_remove("COLIMA_HOME")
        .env_remove("DOCKER_HOST")
        .env_remove("DOCKER_CONTEXT")
        .args(args)
        .output()
        .map_err(|_| "No se encontró Colima en /opt/homebrew/bin.")?;
    if !out.status.success() {
        return Err(String::from_utf8_lossy(&out.stderr)
            .lines()
            .last()
            .unwrap_or("Error de Colima")
            .to_owned());
    }
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}
fn profile() -> R {
    let line = colima(&["list", "--json"])?;
    let v = line
        .lines()
        .filter_map(|l| serde_json::from_str::<Value>(l).ok())
        .find(|x| s(&x["name"]) == "default")
        .ok_or("No se encontró el perfil default de Colima.")?;
    Ok(
        json!({"running":s(&v["status"])=="Running","cpus":num(&v["cpus"]),"memory":num(&v["memory"]),"disk":num(&v["disk"]),"arch":s(&v["arch"])}),
    )
}
type SampleMap = HashMap<String, (u64, u64)>;
static PREV: LazyLock<Mutex<SampleMap>> = LazyLock::new(|| Mutex::new(HashMap::new()));
fn percentage(prev: Option<(u64, u64)>, next: (u64, u64), cores: u64) -> Option<f64> {
    let (p, t) = prev?;
    let dt = next.1.checked_sub(t)?;
    if dt == 0 || next.0 < p {
        return None;
    }
    Some((next.0 - p) as f64 / dt as f64 * cores.max(1) as f64 * 100.)
}
fn stats(id: &str) -> R {
    let data = get(&format!(
        "/containers/{id}/stats?stream=false&one-shot=true"
    ))?;
    let c = &data["cpu_stats"];
    let m = &data["memory_stats"];
    let next = (
        num(&c["cpu_usage"]["total_usage"]),
        num(&c["system_cpu_usage"]),
    );
    let old = PREV.lock().unwrap().insert(id.to_string(), next);
    let cpu = percentage(old, next, num(&c["online_cpus"]));
    let mem = num(&m["usage"]).saturating_sub(num(&m["stats"]["inactive_file"]));
    let net = |key: &str| {
        data["networks"]
            .as_object()
            .into_iter()
            .flat_map(|x| x.values())
            .map(|n| num(&n[key]))
            .sum::<u64>()
    };
    Ok(
        json!({"cpu":cpu,"memory":mem,"limit":num(&m["limit"]),"rx":net("rx_bytes"),"tx":net("tx_bytes"),"pids":num(&data["pids_stats"]["current"])}),
    )
}
fn container(c: &Value) -> Value {
    let id = s(&c["Id"]);
    let labels = &c["Labels"];
    let ports: BTreeSet<_> = arr(&c["Ports"])
        .iter()
        .filter(|p| num(&p["PublicPort"]) > 0)
        .map(|p| (num(&p["PublicPort"]), num(&p["PrivatePort"]), s(&p["Type"])))
        .collect();
    let mounts:Vec<_>=arr(&c["Mounts"]).iter().map(|m|json!({"from":if s(&m["Name"]).is_empty(){s(&m["Source"])}else{s(&m["Name"])},"to":s(&m["Destination"])})).collect();
    json!({"id":id,"name":s(&c["Names"][0]).trim_start_matches('/'),"project":s(&labels["com.docker.compose.project"]),"service":s(&labels["com.docker.compose.service"]),"state":s(&c["State"]),"status":s(&c["Status"]),"image":s(&c["Image"]),"created":num(&c["Created"]),"ports":ports.into_iter().map(|(a,b,p)|json!({"host":a,"guest":b,"proto":p})).collect::<Vec<_>>(),"mounts":mounts})
}
fn snapshot() -> R {
    let raw = get("/containers/json?all=1")?;
    let mut list: Vec<_> = arr(&raw).iter().map(container).collect();
    PREV.lock().unwrap().retain(|id, _| {
        list.iter()
            .any(|c| s(&c["id"]) == id && c["state"] == "running")
    });
    std::thread::scope(|scope| {
        let width = list.len().max(1).div_ceil(4);
        let workers: Vec<_> = list
            .chunks_mut(width)
            .map(|chunk| {
                scope.spawn(move || {
                    for c in chunk {
                        if c["state"] == "running" && hex_id(s(&c["id"])) {
                            c["stats"] = stats(s(&c["id"])).unwrap_or_default();
                        }
                    }
                })
            })
            .collect();
        for w in workers {
            w.join().unwrap()
        }
    });
    list.sort_by_key(|c| (s(&c["project"]).to_owned(), s(&c["name"]).to_owned()));
    Ok(json!(list))
}
fn storage(kind: &str) -> R {
    let mut list = Vec::new();
    if kind == "images" {
        let containers = get("/containers/json?all=1")?;
        for img in arr(&get("/images/json")?) {
            let id = s(&img["Id"]);
            let tags = arr(&img["RepoTags"])
                .iter()
                .map(s)
                .filter(|v| *v != "<none>:<none>")
                .collect::<Vec<_>>()
                .join(", ");
            let uses = arr(&containers)
                .iter()
                .filter(|c| s(&c["ImageID"]) == id)
                .count();
            let key = id.trim_start_matches("sha256:");
            list.push(json!({"id":key,"name":if tags.is_empty(){"Sin etiqueta"}else{&tags},"detail":key.get(..12).unwrap_or(key),"size":num(&img["Size"]),"uses":uses,"dangling":tags.is_empty()}));
        }
    } else {
        for v in arr(&get("/system/df?type=volume")?["Volumes"]) {
            let u = &v["UsageData"];
            list.push(json!({"id":v["Name"],"name":v["Name"],"detail":s(&v["Driver"]),"size":u["Size"].as_i64().unwrap_or(-1),"uses":u["RefCount"].as_i64().unwrap_or(-1),"dangling":false}));
        }
    }
    list.sort_by_key(|v| s(&v["name"]).to_owned());
    Ok(json!(list))
}
fn dispatch(op: &str, id: &str) -> R {
    match op {
        "profile" => return profile(),
        "snapshot" => return snapshot(),
        "images" | "volumes" => return storage(op),
        "logs" if hex_id(id) => return engine::logs(id),
        "on" | "off" | "reboot" => {
            let cmd = match op {
                "on" => "start",
                "off" => "stop",
                _ => "restart",
            };
            colima(&[cmd, "--profile", "default"])?;
        }
        "start" | "stop" | "restart" if hex_id(id) => {
            request("POST", &format!("/containers/{id}/{op}"))?;
        }
        "remove" if hex_id(id) => {
            request("DELETE", &format!("/containers/{id}"))?;
        }
        "removeImage" if hex_id(id) => {
            request("DELETE", &format!("/images/sha256:{id}?noprune=true"))?;
        }
        "removeVolume" if volume_name(id) => {
            request("DELETE", &format!("/volumes/{id}"))?;
        }
        _ => return Err("Acción o identificador inválido.".into()),
    }
    Ok(json!(true))
}
/// # Safety
/// Both inputs must be valid, zero-terminated strings for this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ds_request(op: *const c_char, id: *const c_char) -> *mut c_char {
    let result = std::panic::catch_unwind(|| {
        let op = unsafe { CStr::from_ptr(op) }.to_str().unwrap_or("");
        let id = unsafe { CStr::from_ptr(id) }.to_str().unwrap_or("");
        dispatch(op, id)
    })
    .unwrap_or_else(|_| Err("Error interno de Dársena.".into()));
    let value = match result {
        Ok(x) => json!({"data":x}),
        Err(e) => json!({"error":e}),
    };
    CString::new(value.to_string()).unwrap().into_raw()
}
/// # Safety
/// Pass a pointer returned by ds_request exactly once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ds_free(p: *mut c_char) {
    if !p.is_null() {
        drop(unsafe { CString::from_raw(p) })
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn ids() {
        assert!(!hex_id("foo"));
        assert!(hex_id(&"a".repeat(64)));
        assert!(volume_name("local_1-db.data"));
        for v in ["", "..", "a/b", "x?force=1", "-abc"] {
            assert!(!volume_name(v))
        }
    }
    #[test]
    fn cpu() {
        assert_eq!(percentage(Some((10, 100)), (25, 300), 4), Some(30.));
        assert!(percentage(None, (0, 0), 1).is_none());
        assert!(percentage(Some((5, 5)), (3, 6), 2).is_none())
    }
    #[test]
    fn ports() {
        let p = json!({"PublicPort":3306,"PrivatePort":3306,"Type":"tcp"});
        let c = container(&json!({"Names":["/abc"],"Ports":[p,p]}));
        assert_eq!(arr(&c["ports"]).len(), 1);
        assert_eq!(c["name"], "abc")
    }
    #[test]
    fn refuse() {
        assert!(dispatch("remove", "abc?force=1").is_err());
        assert!(dispatch("removeVolume", "../../").is_err());
        assert!(dispatch("prune", "").is_err())
    }
    #[test]
    #[ignore]
    fn live_read() {
        println!("{}", profile().unwrap());
        let list = snapshot().unwrap();
        for c in arr(&list) {
            println!("{} {}", c["name"], c["stats"]);
            assert!(engine::logs(s(&c["id"])).is_ok());
        }
        for k in ["images", "volumes"] {
            println!("{k} {}", arr(&storage(k).unwrap()).len())
        }
    }
}

#[cfg(test)]
mod lifecycle {
    use super::*;
    // Explicit opt-in. Never use the currently selected container or a user's project.
    #[test]
    #[ignore]
    fn disposable() {
        let name = format!("darsena-test-{}", std::process::id());
        let run = |args: &[&str]| {
            let out = Command::new("/opt/homebrew/bin/docker")
                .args(["--context", "colima"])
                .args(args)
                .output()
                .unwrap();
            assert!(
                out.status.success(),
                "{}",
                String::from_utf8_lossy(&out.stderr)
            );
            String::from_utf8(out.stdout).unwrap().trim().to_string()
        };
        let id = run(&[
            "create",
            "--pull",
            "never",
            "--platform",
            "linux/amd64",
            "--name",
            &name,
            "alpine:3.22",
            "sh",
            "-c",
            "echo darsena-ok; exec sleep 120",
        ]);
        let result = std::panic::catch_unwind(|| {
            dispatch("start", &id).unwrap();
            dispatch("restart", &id).unwrap();
            assert!(dispatch("remove", &id).is_err());
            std::thread::sleep(std::time::Duration::from_millis(450));
            assert!(
                dispatch("logs", &id)
                    .unwrap()
                    .to_string()
                    .contains("darsena-ok")
            );
            dispatch("stop", &id).unwrap();
            dispatch("remove", &id).unwrap();
        });
        if let Err(e) = result {
            run(&["rm", "-f", &id]);
            std::panic::resume_unwind(e)
        }
        let vol = run(&["volume", "create"]);
        dispatch("removeVolume", &vol).unwrap();
    }
}
