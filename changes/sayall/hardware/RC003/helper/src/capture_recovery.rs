//! Recovery decisions shared by the listener and its session read loop.
use std::collections::BTreeSet;

pub const RETRY_MS: u64 = 5_000;

pub fn unique_host(pids: impl IntoIterator<Item = u32>) -> Option<u32> {
    let unique: BTreeSet<u32> = pids.into_iter().filter(|pid| *pid != 0).collect();
    (unique.len() == 1).then(|| *unique.iter().next().unwrap())
}

pub fn silence_expired(elapsed_ms: u64, limit_ms: u64) -> bool {
    elapsed_ms >= limit_ms
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reconnect_uses_the_new_host_even_with_duplicate_registry_entries() {
        assert_eq!(unique_host([52100, 52100]), Some(52100));
    }

    #[test]
    fn disconnected_or_ambiguous_device_must_not_select_an_unrelated_host() {
        assert_eq!(unique_host([]), None);
        assert_eq!(unique_host([0]), None);
        assert_eq!(unique_host([52100, 60000]), None);
    }

    #[test]
    fn silent_socket_releases_listener_but_fresh_idle_heartbeat_does_not() {
        assert!(!silence_expired(4999, RETRY_MS));
        assert!(silence_expired(5000, RETRY_MS));
        assert!(silence_expired(3_600_000, RETRY_MS));
    }
}
