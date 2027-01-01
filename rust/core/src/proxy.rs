//! Proxy settings text -> TDLib `addProxy` fields.

#[derive(Debug, Clone, PartialEq)]
pub enum ProxyKind {
    Socks5 { user: String, pass: String },
    MtProto { secret: String },
}

#[derive(Debug, Clone, PartialEq)]
pub struct Proxy {
    pub host: String,
    pub port: i64,
    pub kind: ProxyKind,
}

/// Accepts `socks5://host:port`, `socks5://user:pass@host:port`, `mtproto://host:port/secret`
/// and plain `host:port` (SOCKS5). Returns None on anything else.
pub fn parse(text: &str) -> Option<Proxy> {
    let t = text.trim();
    let (scheme, rest) = match t.split_once("://") {
        Some((s, r)) => (s.to_ascii_lowercase(), r),
        None => ("socks5".to_string(), t),
    };
    let host_port = |s: &str| -> Option<(String, i64)> {
        let (h, p) = s.rsplit_once(':')?;
        let port: i64 = p.parse().ok()?;
        if h.is_empty() || !(1..=65535).contains(&port) {
            return None;
        }
        Some((h.to_string(), port))
    };
    match scheme.as_str() {
        "socks5" | "socks" => {
            let (auth, hp) = match rest.rsplit_once('@') {
                Some((a, h)) => (Some(a), h),
                None => (None, rest),
            };
            let (host, port) = host_port(hp)?;
            let (user, pass) = auth
                .and_then(|a| a.split_once(':'))
                .map(|(u, p)| (u.to_string(), p.to_string()))
                .unwrap_or_default();
            Some(Proxy {
                host,
                port,
                kind: ProxyKind::Socks5 { user, pass },
            })
        }
        "mtproto" | "mtproxy" => {
            let (hp, secret) = rest.split_once('/')?;
            let (host, port) = host_port(hp)?;
            if secret.is_empty() {
                return None;
            }
            Some(Proxy {
                host,
                port,
                kind: ProxyKind::MtProto {
                    secret: secret.to_string(),
                },
            })
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_common_forms() {
        let p = parse("127.0.0.1:1080").unwrap();
        assert_eq!((p.host.as_str(), p.port), ("127.0.0.1", 1080));
        assert_eq!(
            p.kind,
            ProxyKind::Socks5 {
                user: String::new(),
                pass: String::new()
            }
        );
        let p = parse("socks5://me:pw@proxy.example:9050").unwrap();
        assert_eq!(
            p.kind,
            ProxyKind::Socks5 {
                user: "me".into(),
                pass: "pw".into()
            }
        );
        let p = parse("mtproto://p.example:443/ee00ff").unwrap();
        assert_eq!(
            p.kind,
            ProxyKind::MtProto {
                secret: "ee00ff".into()
            }
        );
    }

    #[test]
    fn rejects_garbage() {
        for bad in [
            "",
            "host",
            "host:0",
            "host:70000",
            "ftp://h:1",
            "mtproto://h:1",
            ":80",
        ] {
            assert!(parse(bad).is_none(), "{bad}");
        }
    }
}
