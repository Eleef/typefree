use std::collections::BTreeMap;
use std::net::{IpAddr, Ipv4Addr};

use local_ip_address::list_afinet_netifas;
use serde::Serialize;

use super::PairingError;

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct PairingIpv4Candidate {
    pub ip: Ipv4Addr,
    pub interface_name: String,
    pub interface_alias: String,
    pub is_virtual: bool,
    pub is_tunnel_or_vpn: bool,
    pub is_loopback_like: bool,
    pub priority_score: i32,
}

impl PairingIpv4Candidate {
    #[must_use]
    pub fn from_ipv4(ip: Ipv4Addr) -> Self {
        Self::from_interface(ip.to_string(), ip)
    }

    #[must_use]
    pub fn from_interface(interface_name: String, ip: Ipv4Addr) -> Self {
        let lower_name = interface_name.to_lowercase();
        let is_virtual = is_virtual_interface(&lower_name);
        let is_tunnel_or_vpn = is_tunnel_interface(&lower_name);
        let is_loopback_like =
            lower_name.contains("loopback") || lower_name.contains("lo") || ip.is_loopback();
        let priority_score = compute_priority_score(&lower_name, ip);

        Self {
            ip,
            interface_alias: interface_name.clone(),
            interface_name,
            is_virtual,
            is_tunnel_or_vpn,
            is_loopback_like,
            priority_score,
        }
    }

    #[must_use]
    pub fn priority_label(&self) -> &'static str {
        if self.is_tunnel_or_vpn {
            "Tunnel adapter"
        } else if self.is_virtual {
            "Virtual adapter"
        } else if self.is_loopback_like {
            "Loopback-like"
        } else {
            "Recommended network"
        }
    }
}

pub fn ranked_private_ipv4_candidates() -> Result<Vec<PairingIpv4Candidate>, PairingError> {
    let mut unique = BTreeMap::new();

    for (name, address) in list_afinet_netifas().map_err(|_| PairingError::NoPrivateIpv4)? {
        if let IpAddr::V4(ipv4) = address {
            if ipv4.is_private() {
                unique
                    .entry(ipv4)
                    .or_insert_with(|| PairingIpv4Candidate::from_interface(name, ipv4));
            }
        }
    }

    let mut candidates: Vec<_> = unique.into_values().collect();
    sort_candidates(&mut candidates);
    if candidates.is_empty() {
        return Err(PairingError::NoPrivateIpv4);
    }
    Ok(candidates)
}

pub fn sort_candidates(candidates: &mut [PairingIpv4Candidate]) {
    candidates.sort_by(|left, right| {
        right
            .priority_score
            .cmp(&left.priority_score)
            .then_with(|| left.ip.octets().cmp(&right.ip.octets()))
            .then_with(|| left.interface_name.cmp(&right.interface_name))
    });
}

#[must_use]
pub fn select_private_ipv4(addresses: impl IntoIterator<Item = Ipv4Addr>) -> Option<Ipv4Addr> {
    let mut candidates: Vec<_> = addresses
        .into_iter()
        .filter(Ipv4Addr::is_private)
        .map(PairingIpv4Candidate::from_ipv4)
        .collect();
    sort_candidates(&mut candidates);
    candidates.first().map(|candidate| candidate.ip)
}

fn compute_priority_score(interface_name: &str, ip: Ipv4Addr) -> i32 {
    let mut score = private_range_score(ip);

    if is_loopback_interface(interface_name) {
        score -= 250;
    }
    if is_virtual_interface(interface_name) {
        score -= 120;
    }
    if is_tunnel_interface(interface_name) {
        score -= 160;
    }
    if is_physical_lan_name(interface_name) {
        score += 120;
    }
    if interface_name.contains("adapter") {
        score -= 20;
    }
    if interface_name.contains("default switch") {
        score -= 80;
    }

    score
}

fn private_range_score(ip: Ipv4Addr) -> i32 {
    let octets = ip.octets();
    if octets[0] == 192 && octets[1] == 168 {
        300
    } else if octets[0] == 172 && (16..=31).contains(&octets[1]) {
        220
    } else if octets[0] == 10 {
        140
    } else {
        50
    }
}

fn is_loopback_interface(interface_name: &str) -> bool {
    interface_name.contains("loopback") || interface_name == "lo"
}

fn is_physical_lan_name(interface_name: &str) -> bool {
    [
        "ethernet",
        "wi-fi",
        "wifi",
        "wlan",
        "lan",
        "以太网",
        "无线",
        "本地连接",
    ]
    .iter()
    .any(|marker| interface_name.contains(marker))
}

fn is_virtual_interface(interface_name: &str) -> bool {
    [
        "vmware",
        "virtual",
        "vethernet",
        "hyper-v",
        "default switch",
        "docker",
        "wsl",
        "vbox",
        "virtualbox",
        "qemu",
        "podman",
    ]
    .iter()
    .any(|marker| interface_name.contains(marker))
}

fn is_tunnel_interface(interface_name: &str) -> bool {
    [
        "wireguard",
        "nodebabylink",
        "tailscale",
        "zerotier",
        "vpn",
        "tunnel",
        "tun",
        "tap",
    ]
    .iter()
    .any(|marker| interface_name.contains(marker))
}

#[cfg(test)]
mod tests {
    use std::net::Ipv4Addr;

    use super::{PairingIpv4Candidate, sort_candidates};

    #[test]
    fn physical_lan_candidate_ranks_above_wireguard_and_vmware() {
        let mut candidates = vec![
            PairingIpv4Candidate::from_interface(
                "NodeBabyLink".to_owned(),
                Ipv4Addr::new(10, 222, 222, 1),
            ),
            PairingIpv4Candidate::from_interface(
                "VMware Network Adapter VMnet1".to_owned(),
                Ipv4Addr::new(192, 168, 145, 1),
            ),
            PairingIpv4Candidate::from_interface(
                "以太网".to_owned(),
                Ipv4Addr::new(192, 168, 6, 100),
            ),
        ];

        sort_candidates(&mut candidates);

        assert_eq!(candidates[0].ip, Ipv4Addr::new(192, 168, 6, 100));
        assert!(candidates[0].priority_score > candidates[1].priority_score);
        assert!(candidates[1].priority_score > candidates[2].priority_score);
    }
}
