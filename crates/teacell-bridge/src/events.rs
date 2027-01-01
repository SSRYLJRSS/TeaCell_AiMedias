//! Shared event hub: forwards every core event (channel name + payload) unchanged
//! to all active `StreamSink<AppEvent>` subscriptions.

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Mutex, OnceLock};

use serde_json::Value;

/// The 12 event channels published by `teacell-core`.
pub const EVENT_CHANNELS: [&str; 12] = [
    "agent-host-event",
    "ai://progress",
    "dedup://progress",
    "export://progress",
    "import://progress",
    "palette://updated",
    "media_refill://progress",
    "palette_colors://done",
    "ollama://pull-progress",
    "ollama://install-log",
    "ollama://install-progress",
    "super-search://progress",
];

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HubEvent {
    pub channel: String,
    pub payload: String,
}

struct Subscriber {
    token: u64,
    sender: Sender<HubEvent>,
    cancel: Arc<AtomicBool>,
}

pub struct EventHub {
    next_token: AtomicU64,
    subscribers: Mutex<HashMap<u32, Subscriber>>,
}

impl EventHub {
    pub(crate) fn new() -> Self {
        Self {
            next_token: AtomicU64::new(1),
            subscribers: Mutex::new(HashMap::new()),
        }
    }

    /// Deliver one event to every active subscriber. The channel name and the
    /// JSON payload are forwarded verbatim; no channel filtering happens here.
    pub fn publish(&self, channel: &str, payload: Value) {
        let payload = serde_json::to_string(&payload).unwrap_or_else(|_| "null".to_string());
        let mut guard = self
            .subscribers
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let mut dead = Vec::new();
        for (id, subscriber) in guard.iter() {
            let event = HubEvent {
                channel: channel.to_string(),
                payload: payload.clone(),
            };
            if subscriber.sender.send(event).is_err() {
                dead.push(*id);
            }
        }
        for id in dead {
            guard.remove(&id);
        }
    }

    /// Register a subscriber under a caller-chosen id (ids may be reused after
    /// unsubscribe; replacing a live id cancels the previous subscription).
    pub fn register(&self, subscription_id: u32) -> (u64, Receiver<HubEvent>, Arc<AtomicBool>) {
        let token = self.next_token.fetch_add(1, Ordering::Relaxed);
        let (sender, receiver) = mpsc::channel();
        let cancel = Arc::new(AtomicBool::new(false));
        let mut guard = self
            .subscribers
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if let Some(previous) = guard.insert(
            subscription_id,
            Subscriber {
                token,
                sender,
                cancel: Arc::clone(&cancel),
            },
        ) {
            previous.cancel.store(true, Ordering::Release);
        }
        (token, receiver, cancel)
    }

    pub fn unsubscribe(&self, subscription_id: u32) -> bool {
        let removed = {
            let mut guard = self
                .subscribers
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            guard.remove(&subscription_id)
        };
        match removed {
            Some(subscriber) => {
                subscriber.cancel.store(true, Ordering::Release);
                true
            }
            None => false,
        }
    }

    /// Remove the subscription only if it is still the one identified by `token`.
    pub fn remove_if_token(&self, subscription_id: u32, token: u64) {
        let mut guard = self
            .subscribers
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let matches = guard
            .get(&subscription_id)
            .is_some_and(|subscriber| subscriber.token == token);
        if matches {
            if let Some(subscriber) = guard.remove(&subscription_id) {
                subscriber.cancel.store(true, Ordering::Release);
            }
        }
    }

    /// Cancel and clear every active subscriber (used on application shutdown).
    pub fn close_all(&self) {
        let drained: Vec<Subscriber> = {
            let mut guard = self
                .subscribers
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            guard.drain().map(|(_, subscriber)| subscriber).collect()
        };
        for subscriber in drained {
            subscriber.cancel.store(true, Ordering::Release);
        }
    }

    pub fn subscriber_count(&self) -> usize {
        self.subscribers
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .len()
    }
}

pub fn hub() -> &'static EventHub {
    static HUB: OnceLock<EventHub> = OnceLock::new();
    HUB.get_or_init(EventHub::new)
}
