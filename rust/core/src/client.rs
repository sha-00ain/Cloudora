//! Request/response correlation on top of a [`Transport`].
//!
//! One receiver thread blocks in `td_receive`. Replies carry the `@extra`
//! tag we attached, and are routed to whoever asked; everything else is an
//! update and goes to the update channel.

use crate::json::Json;
use crate::transport::Transport;
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Mutex};
use std::time::Duration;

#[derive(Debug, Clone, PartialEq)]
pub struct TdError {
    pub code: i64,
    pub message: String,
}

impl std::fmt::Display for TdError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{} ({})", self.message, self.code)
    }
}

impl std::error::Error for TdError {}

type Waiters = Mutex<HashMap<u64, Sender<Json>>>;

pub struct Client {
    transport: Arc<dyn Transport>,
    waiters: Arc<Waiters>,
    next: AtomicU64,
    stop: Arc<AtomicBool>,
}

impl Client {
    /// Starts the receive thread. Updates (anything that is not a reply) are
    /// delivered on the returned channel.
    pub fn start(transport: Arc<dyn Transport>) -> (Client, Receiver<Json>) {
        let waiters: Arc<Waiters> = Arc::new(Mutex::new(HashMap::new()));
        let stop = Arc::new(AtomicBool::new(false));
        let (utx, urx) = mpsc::channel();
        {
            let (t, w, s) = (transport.clone(), waiters.clone(), stop.clone());
            std::thread::Builder::new()
                .name("td-receive".into())
                .spawn(move || receive_loop(t, w, s, utx))
                .expect("spawn receiver");
        }
        (
            Client {
                transport,
                waiters,
                next: AtomicU64::new(1),
                stop,
            },
            urx,
        )
    }

    /// Sends a request and returns a channel that yields exactly one reply.
    pub fn request(&self, mut req: Json) -> Receiver<Json> {
        let id = self.next.fetch_add(1, Ordering::Relaxed);
        let (tx, rx) = mpsc::channel();
        if let Json::Obj(m) = &mut req {
            m.insert("@extra".into(), Json::Int(id as i64));
        }
        self.waiters.lock().unwrap().insert(id, tx);
        self.transport.send(&req.to_json());
        rx
    }

    /// Fire-and-forget (the reply is still consumed internally).
    pub fn send(&self, req: Json) {
        drop(self.request(req));
    }

    /// Waits for the reply and turns TDLib `error` objects into `Err`.
    pub fn call(&self, req: Json, timeout: Duration) -> Result<Json, TdError> {
        let rx = self.request(req);
        match rx.recv_timeout(timeout) {
            Ok(v) if v.kind() == "error" => Err(TdError {
                code: v.get("code").as_i64().unwrap_or(0),
                message: v.get("message").str_or("unknown error").to_string(),
            }),
            Ok(v) => Ok(v),
            Err(_) => Err(TdError {
                code: 408,
                message: "timeout".into(),
            }),
        }
    }

    /// Synchronous TDLib method (logging, text parsing, ...).
    pub fn execute(&self, req: &Json) -> Option<Json> {
        Json::parse(&self.transport.execute(&req.to_json())?).ok()
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
    }
}

fn receive_loop(
    t: Arc<dyn Transport>,
    waiters: Arc<Waiters>,
    stop: Arc<AtomicBool>,
    updates: Sender<Json>,
) {
    while !stop.load(Ordering::Relaxed) {
        let Some(text) = t.receive(1.0) else { continue };
        let Ok(v) = Json::parse(&text) else { continue };
        if let Some(id) = v.get("@extra").as_i64() {
            let tx = waiters.lock().unwrap().remove(&(id as u64));
            if let Some(tx) = tx {
                let _ = tx.send(v);
                continue;
            }
        }
        if updates.send(v).is_err() {
            break; // nobody listens any more
        }
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use std::collections::VecDeque;
    use std::sync::Condvar;

    /// Scripted TDLib: echoes `@extra` for requests it knows, can inject updates.
    pub struct Fake {
        pub sent: Mutex<Vec<String>>,
        out: Mutex<VecDeque<String>>,
        cv: Condvar,
    }

    impl Fake {
        pub fn new() -> Arc<Fake> {
            Arc::new(Fake {
                sent: Mutex::new(vec![]),
                out: Mutex::new(VecDeque::new()),
                cv: Condvar::new(),
            })
        }
        pub fn push(&self, json: &str) {
            self.out.lock().unwrap().push_back(json.to_string());
            self.cv.notify_all();
        }
    }

    impl Transport for Fake {
        fn send(&self, json: &str) {
            self.sent.lock().unwrap().push(json.to_string());
            let v = Json::parse(json).unwrap();
            let extra = v.get("@extra").as_i64().unwrap_or(0);
            let reply = match v.kind() {
                "getMe" => {
                    format!(r#"{{"@type":"user","id":7,"first_name":"Ada","@extra":{extra}}}"#)
                }
                "boom" => {
                    format!(r#"{{"@type":"error","code":400,"message":"BAD","@extra":{extra}}}"#)
                }
                _ => return,
            };
            self.push(&reply);
        }
        fn receive(&self, timeout: f64) -> Option<String> {
            let mut q = self.out.lock().unwrap();
            if q.is_empty() {
                q = self
                    .cv
                    .wait_timeout(q, Duration::from_secs_f64(timeout.min(0.05)))
                    .unwrap()
                    .0;
            }
            q.pop_front()
        }
        fn execute(&self, _: &str) -> Option<String> {
            Some(r#"{"@type":"ok"}"#.into())
        }
    }

    #[test]
    fn replies_are_routed_and_updates_pass_through() {
        let f = Fake::new();
        let (c, updates) = Client::start(f.clone());
        f.push(r#"{"@type":"updateOption","name":"x"}"#);
        let me = c
            .call(
                Json::obj([("@type", "getMe".into())]),
                Duration::from_secs(2),
            )
            .unwrap();
        assert_eq!(me.get("first_name").as_str(), Some("Ada"));
        let u = updates.recv_timeout(Duration::from_secs(2)).unwrap();
        assert_eq!(u.kind(), "updateOption");
    }

    #[test]
    fn errors_are_mapped() {
        let f = Fake::new();
        let (c, _u) = Client::start(f);
        let e = c
            .call(
                Json::obj([("@type", "boom".into())]),
                Duration::from_secs(2),
            )
            .unwrap_err();
        assert_eq!((e.code, e.message.as_str()), (400, "BAD"));
    }

    #[test]
    fn timeout_is_reported() {
        let f = Fake::new();
        let (c, _u) = Client::start(f);
        let e = c
            .call(
                Json::obj([("@type", "silent".into())]),
                Duration::from_millis(100),
            )
            .unwrap_err();
        assert_eq!(e.code, 408);
    }
}
