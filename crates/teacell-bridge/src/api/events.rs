//! Event bridge: one `StreamSink<AppEvent>` subscription carries all 12 core
//! event channels with the original channel name and payload JSON untouched.

use std::sync::atomic::Ordering;
use std::sync::mpsc::RecvTimeoutError;
use std::time::Duration;

use crate::error::BridgeError;
use crate::frb_generated::StreamSink;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AppEvent {
    pub channel: String,
    pub payload: String,
}

/// Subscribe to all core events. `subscription_id` is caller-chosen and used by
/// [`unsubscribe_events`]; FRB turns this function into a Dart `Stream<AppEvent>`.
pub fn subscribe_events(
    subscription_id: u32,
    sink: StreamSink<AppEvent>,
) -> Result<(), BridgeError> {
    let hub = crate::events::hub();
    let (token, receiver, cancel) = hub.register(subscription_id);
    loop {
        if cancel.load(Ordering::Acquire) {
            hub.remove_if_token(subscription_id, token);
            return Ok(());
        }
        match receiver.recv_timeout(Duration::from_millis(50)) {
            Ok(event) => {
                let app_event = AppEvent {
                    channel: event.channel,
                    payload: event.payload,
                };
                if sink.add(app_event).is_err() {
                    hub.remove_if_token(subscription_id, token);
                    return Ok(());
                }
            }
            Err(RecvTimeoutError::Timeout) => continue,
            Err(RecvTimeoutError::Disconnected) => {
                hub.remove_if_token(subscription_id, token);
                return Ok(());
            }
        }
    }
}

/// Cancel an active subscription; returns whether the id was registered.
pub fn unsubscribe_events(subscription_id: u32) -> Result<bool, BridgeError> {
    Ok(crate::events::hub().unsubscribe(subscription_id))
}

/// The complete 12-channel event catalog, in the order documented by the plan.
pub fn event_channels() -> Result<Vec<String>, BridgeError> {
    Ok(crate::events::EVENT_CHANNELS
        .iter()
        .map(|channel| (*channel).to_string())
        .collect())
}
