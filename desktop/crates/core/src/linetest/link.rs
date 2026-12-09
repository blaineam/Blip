//! Which local interface carries the test, and what it negotiated. Speed comes from the
//! platform's interface list (`/sys/class/net/<if>/speed` on Linux, `GetIfEntry2` on Windows —
//! already folded into [`Interface::link_speed_bps`]); duplex is read from sysfs on Linux and
//! unknown elsewhere. Unknown is `None`, never a guess.

use std::net::{IpAddr, UdpSocket};

use crate::model::{Interface, InterfaceKind};

use super::verdict::LinkInfo;

/// The local address the OS would use to reach `remote` (a connected UDP socket sends nothing).
pub fn local_ip_for(remote: IpAddr) -> Option<IpAddr> {
    let bind = if remote.is_ipv4() { "0.0.0.0:0" } else { "[::]:0" };
    let s = UdpSocket::bind(bind).ok()?;
    s.connect((remote, 9)).ok()?;
    s.local_addr().ok().map(|a| a.ip())
}

/// Reads `/sys/class/net/<name>/duplex` ("full" / "half"; "unknown" and errors are `None`).
fn sysfs_duplex(name: &str) -> Option<bool> {
    let raw = std::fs::read_to_string(format!("/sys/class/net/{name}/duplex")).ok()?;
    parse_duplex(&raw)
}

pub fn parse_duplex(raw: &str) -> Option<bool> {
    match raw.trim() {
        "full" => Some(true),
        "half" => Some(false),
        _ => None,
    }
}

/// Finds the interface that owns `local` and describes its link.
pub fn resolve(local: IpAddr, interfaces: &[Interface]) -> Option<LinkInfo> {
    let text = local.to_string();
    let i = interfaces
        .iter()
        .find(|i| i.ipv4.iter().chain(i.ipv6.iter()).any(|a| *a == text))?;
    Some(describe(i, cfg!(target_os = "linux")))
}

fn describe(i: &Interface, read_sysfs: bool) -> LinkInfo {
    // Wi-Fi, cellular and virtual adapters negotiate no wired speed worth judging.
    let wired = i.kind == InterfaceKind::Ethernet || i.kind == InterfaceKind::Other;
    let speed = if wired {
        i.link_speed_bps.map(|b| b / 1_000_000).filter(|s| *s > 0)
    } else {
        None
    };
    let duplex = if wired && read_sysfs {
        sysfs_duplex(&i.id).or_else(|| sysfs_duplex(&i.name))
    } else {
        None
    };
    LinkInfo {
        interface: if i.name.is_empty() {
            i.id.clone()
        } else {
            i.name.clone()
        },
        speed_mbps: speed,
        full_duplex: duplex,
        wifi: i.kind == InterfaceKind::WiFi,
        usb_limit_mbps: None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn iface(kind: InterfaceKind, speed: Option<u64>) -> Interface {
        Interface {
            id: "nope0".into(),
            name: "Ethernet".into(),
            kind,
            ipv4: vec!["10.0.0.5".into()],
            link_speed_bps: speed,
            ..Default::default()
        }
    }

    #[test]
    fn duplex_parsing() {
        assert_eq!(parse_duplex("full\n"), Some(true));
        assert_eq!(parse_duplex("half"), Some(false));
        assert_eq!(parse_duplex("unknown"), None);
        assert_eq!(parse_duplex(""), None);
    }

    #[test]
    fn resolves_by_address() {
        let ifs = vec![
            iface(InterfaceKind::Ethernet, Some(2_500_000_000)),
            Interface {
                ipv4: vec!["192.168.1.2".into()],
                ..iface(InterfaceKind::WiFi, Some(866_000_000))
            },
        ];
        let l = resolve("10.0.0.5".parse().unwrap(), &ifs).unwrap();
        assert_eq!(l.speed_mbps, Some(2500));
        assert_eq!(l.interface, "Ethernet");
        assert_eq!(l.full_duplex, None);
        // Wi-Fi: speed is unknown, not the radio's rate.
        let w = resolve("192.168.1.2".parse().unwrap(), &ifs).unwrap();
        assert_eq!(w.speed_mbps, None);
        assert!(w.wifi && !l.wifi);
        assert!(resolve("172.16.0.1".parse().unwrap(), &ifs).is_none());
    }

    #[test]
    fn zero_speed_is_unknown() {
        let l = describe(&iface(InterfaceKind::Ethernet, Some(0)), false);
        assert_eq!(l.speed_mbps, None);
        let l = describe(&iface(InterfaceKind::Ethernet, None), true);
        assert_eq!(l.speed_mbps, None);
        let mut i = iface(InterfaceKind::Ethernet, None);
        i.name.clear();
        assert_eq!(describe(&i, false).interface, "nope0");
    }

    #[test]
    fn local_ip_for_loopback() {
        assert_eq!(
            local_ip_for("127.0.0.1".parse().unwrap()),
            Some("127.0.0.1".parse().unwrap())
        );
    }
}
