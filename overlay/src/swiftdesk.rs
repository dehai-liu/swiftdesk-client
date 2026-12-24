//! SwiftDesk compile-time defaults: built-in relay cluster, LAN-first connect,
//! and smoothness options. Kept as a dedicated module so the overlay stays
//! easy to review against rustdesk 1.5.5.

use hbb_common::{
    config::{self, Config, LanPeers, RENDEZVOUS_PORT},
    log,
};
use serde_derive::Serialize;
use std::sync::Once;

pub const BUILTIN_HOST: &str = "118.25.127.91";
pub const BUILTIN_PUB_KEY: &str = "8vSpupu+f9ZCOVTXvMj8imd2m9rd+YrSdr3QrCJQT5M=";
const LAN_DIRECT_TIMEOUT_MS: u64 = 1200;

static APPLY_DEFAULTS: Once = Once::new();

/// A single relay / ID node. Extra fields are reserved for a future
/// multi-region cluster without changing the on-disk shape.
#[derive(Debug, Clone, Serialize)]
pub struct ClusterNode {
    pub id: String,
    pub role: String,
    pub region: String,
    pub weight: u32,
    pub enabled: bool,
    pub rendezvous: String,
    pub relay: String,
    pub public_key: String,
}

/// Cluster configuration loaded by the client. `fetch_url` is the extension
/// point for pulling a remote node list later; it is unused in v0.2.
#[derive(Debug, Clone, Serialize)]
pub struct ClusterConfig {
    pub version: u32,
    pub active: String,
    pub fetch_url: String,
    pub fetch_interval_secs: u32,
    pub nodes: Vec<ClusterNode>,
}

impl ClusterConfig {
    pub fn builtin() -> Self {
        Self {
            version: 1,
            active: "cn-east-1".to_owned(),
            fetch_url: String::new(),
            fetch_interval_secs: 0,
            nodes: vec![ClusterNode {
                id: "cn-east-1".to_owned(),
                role: "primary".to_owned(),
                region: "cn-east".to_owned(),
                weight: 100,
                enabled: true,
                rendezvous: BUILTIN_HOST.to_owned(),
                relay: BUILTIN_HOST.to_owned(),
                public_key: BUILTIN_PUB_KEY.to_owned(),
            }],
        }
    }

    pub fn active_node(&self) -> Option<&ClusterNode> {
        self.nodes
            .iter()
            .find(|n| n.enabled && n.id == self.active)
            .or_else(|| self.nodes.iter().find(|n| n.enabled))
    }

    pub fn backup_nodes(&self) -> Vec<&ClusterNode> {
        self.nodes
            .iter()
            .filter(|n| n.enabled && n.id != self.active)
            .collect()
    }
}

pub fn builtin_cluster() -> ClusterConfig {
    ClusterConfig::builtin()
}

/// Inject default options so a freshly downloaded app talks to the built-in
/// node, prefers LAN, enables hardware codecs, and targets 60 fps. User-set
/// values in CONFIG2 still win because `Config::get_option` reads them first.
pub fn apply_builtin_defaults() {
    APPLY_DEFAULTS.call_once(|| {
        let cluster = ClusterConfig::builtin();
        let Some(node) = cluster.active_node() else {
            return;
        };

        insert_default(
            &config::DEFAULT_SETTINGS,
            "custom-rendezvous-server",
            &node.rendezvous,
        );
        insert_default(&config::DEFAULT_SETTINGS, "relay-server", &node.relay);
        insert_default(&config::DEFAULT_SETTINGS, "key", &node.public_key);
        insert_default(&config::DEFAULT_SETTINGS, "direct-server", "Y");
        insert_default(&config::DEFAULT_SETTINGS, "enable-hwcodec", "Y");
        insert_default(&config::DEFAULT_SETTINGS, "enable-lan-discovery", "Y");
        insert_default(&config::DEFAULT_SETTINGS, "disable-udp", "N");

        insert_default(&config::DEFAULT_DISPLAY_SETTINGS, "custom-fps", "60");
        insert_default(&config::DEFAULT_DISPLAY_SETTINGS, "codec-preference", "auto");
        insert_default(&config::DEFAULT_DISPLAY_SETTINGS, "image_quality", "balanced");

        insert_default(&config::DEFAULT_LOCAL_SETTINGS, "enable-udp-punch", "Y");
        insert_default(&config::DEFAULT_LOCAL_SETTINGS, "enable-tcp-punch", "Y");
        insert_default(&config::BUILTIN_SETTINGS, "hide-powered-by-me", "Y");

        log::info!(
            "SwiftDesk cluster active={} rendezvous={} backups={}",
            cluster.active,
            node.rendezvous,
            cluster.backup_nodes().len()
        );
    });
}

fn insert_default(
    map: &std::sync::RwLock<std::collections::HashMap<String, String>>,
    key: &str,
    value: &str,
) {
    map.write()
        .unwrap()
        .entry(key.to_owned())
        .or_insert_with(|| value.to_owned());
}

fn normalize_id(id: &str) -> String {
    id.chars().filter(|c| !c.is_whitespace()).collect()
}

/// Direct-access address for a peer that LAN discovery already found.
/// Port matches `direct-server` (`RENDEZVOUS_PORT + 2`, default 21118).
pub fn lan_direct_addr(id: &str) -> Option<String> {
    let id = normalize_id(id);
    if id.is_empty() {
        return None;
    }
    let port = Config::get_option("direct-access-port")
        .parse::<i32>()
        .unwrap_or(0);
    let port = if port > 0 {
        port
    } else {
        RENDEZVOUS_PORT + 2
    };
    for peer in LanPeers::load().peers {
        if normalize_id(&peer.id) != id {
            continue;
        }
        let mut v4 = None;
        let mut v6 = None;
        for ip in peer.ip_mac.keys() {
            if ip.is_empty() {
                continue;
            }
            if ip.contains(':') {
                if v6.is_none() {
                    v6 = Some(ip.clone());
                }
            } else if v4.is_none() {
                v4 = Some(ip.clone());
            }
        }
        let ip = v4.or(v6)?;
        return Some(if ip.contains(':') {
            format!("[{ip}]:{port}")
        } else {
            format!("{ip}:{port}")
        });
    }
    None
}

pub fn lan_direct_timeout_ms() -> u64 {
    LAN_DIRECT_TIMEOUT_MS
}
