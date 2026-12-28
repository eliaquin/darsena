//! Cliente para el socket local de Colima. No abre puertos ni sigue redirecciones.
use super::*;
use std::{
    io::{Read, Write},
    os::unix::net::UnixStream,
    time::Duration,
};
const MAX: u64 = 16 * 1024 * 1024;

fn response(data: &[u8]) -> Result<(u16, Vec<u8>), String> {
    let pos = data
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .ok_or("Respuesta de Docker incompleta")?;
    let header = String::from_utf8_lossy(&data[..pos]).to_lowercase();
    let status = header
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .ok_or("Estado HTTP desconocido")?;
    let mut body = &data[pos + 4..];
    if header.contains("transfer-encoding: chunked") {
        let mut decoded = Vec::new();
        loop {
            let nl = body
                .windows(2)
                .position(|w| w == b"\r\n")
                .ok_or("Bloque de Docker incompleto")?;
            let size = usize::from_str_radix(
                String::from_utf8_lossy(&body[..nl])
                    .split(';')
                    .next()
                    .unwrap_or(""),
                16,
            )
            .map_err(|_| "Longitud inválida")?;
            if size == 0 {
                return Ok((status, decoded));
            }
            body = &body[nl + 2..];
            if size > body.len().saturating_sub(2) || body.get(size..size + 2) != Some(b"\r\n") {
                return Err("Bloque truncado".into());
            }
            decoded.extend_from_slice(&body[..size]);
            body = &body[size + 2..];
        }
    }
    Ok((status, body.to_vec()))
}
pub fn request(method: &str, path: &str) -> Result<Vec<u8>, String> {
    let socket = format!(
        "{}/.colima/default/docker.sock",
        std::env::var("HOME").map_err(|_| "Falta HOME")?
    );
    let mut stream =
        UnixStream::connect(socket).map_err(|_| "No se pudo conectar con Docker en Colima.")?;
    let timeout = if method == "GET" { 8 } else { 50 };
    let io = |e: std::io::Error| e.to_string();
    stream
        .set_read_timeout(Some(Duration::from_secs(timeout)))
        .map_err(io)?;
    stream
        .set_write_timeout(Some(Duration::from_secs(3)))
        .map_err(io)?;
    write!(stream,"{method} /v1.47{path} HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\nContent-Length: 0\r\n\r\n").map_err(io)?;
    let mut buf = Vec::new();
    stream.take(MAX + 1).read_to_end(&mut buf).map_err(io)?;
    if buf.len() as u64 > MAX {
        return Err("La respuesta supera 16 MiB.".into());
    }
    let (code, body) = response(&buf)?;
    if !(200..300).contains(&code) {
        let msg = serde_json::from_slice::<Value>(&body).unwrap_or_default();
        return Err(msg["message"]
            .as_str()
            .unwrap_or("Docker no pudo completar la operación.")
            .to_string());
    }
    Ok(body)
}
pub fn get(path: &str) -> R {
    serde_json::from_slice(&request("GET", path)?).map_err(|e| e.to_string())
}
pub fn logs(id: &str) -> R {
    let raw = request(
        "GET",
        &format!("/containers/{id}/logs?stdout=1&stderr=1&tail=250&timestamps=1"),
    )?;
    let bytes = demux(&raw)?;
    let txt = String::from_utf8_lossy(&bytes);
    let mut clean = String::new();
    let mut it = txt.chars();
    while let Some(c) = it.next() {
        if c == '\x1b' && it.clone().next() == Some('[') {
            it.next();
            for a in it.by_ref() {
                if ('@'..='~').contains(&a) {
                    break;
                }
            }
        } else if !c.is_control() || c == '\n' || c == '\t' {
            clean.push(c)
        }
    }
    let lines: Vec<_> = clean
        .lines()
        .map(|line| {
            let (t, msg) = line.split_once(' ').unwrap_or(("", line));
            let short = if t.as_bytes().get(10) == Some(&b'T') {
                t.get(11..19).unwrap_or("")
            } else {
                ""
            };
            if short.is_empty() {
                line.to_owned()
            } else {
                format!("{short}   {msg}")
            }
        })
        .collect();
    Ok(json!(lines))
}
fn demux(raw: &[u8]) -> Result<Vec<u8>, String> {
    if !matches!(raw.first(), Some(1 | 2)) {
        return Ok(raw.to_vec());
    }
    let mut buf = raw;
    let mut result = Vec::new();
    while buf.len() >= 8 {
        let n = u32::from_be_bytes(buf[4..8].try_into().unwrap()) as usize;
        if n > buf.len() - 8 {
            return Err("Registro incompleto".into());
        }
        result.extend_from_slice(&buf[8..8 + n]);
        buf = &buf[8 + n..];
    }
    if !buf.is_empty() {
        return Err("Cabecera incompleta".into());
    }
    Ok(result)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn chunks() {
        assert_eq!(response(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nab\r\n1\r\nc\r\n0\r\n\r\n").unwrap().1,b"abc")
    }
    #[test]
    fn truncated() {
        assert!(response(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n4\r\nxx").is_err())
    }
    #[test]
    fn logs() {
        assert_eq!(
            demux(b"\x01\0\0\0\0\0\0\x02ab\x02\0\0\0\0\0\0\x01c").unwrap(),
            b"abc"
        );
        assert!(demux(b"\x02\0\0\0\0\0\0\x05z").is_err());
        assert_eq!(demux(b"hello").unwrap(), b"hello")
    }
}
