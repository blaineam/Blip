//! The few OS calls the line test needs beyond `std`: socket buffer sizes, the TCP stack's own
//! retransmit counter and this process's CPU time. Each returns `None` where a platform can't
//! say (unknown is never reported as zero).

use std::net::{TcpStream, UdpSocket};

#[cfg(unix)]
mod imp {
    use std::os::fd::AsRawFd;

    pub fn set_buf(fd: i32, recv: bool, bytes: u32) -> Option<u64> {
        let opt = if recv { libc::SO_RCVBUF } else { libc::SO_SNDBUF };
        let v = bytes as libc::c_int;
        // SAFETY: `v` outlives the call and the length matches.
        unsafe {
            libc::setsockopt(
                fd,
                libc::SOL_SOCKET,
                opt,
                &v as *const _ as *const libc::c_void,
                std::mem::size_of::<libc::c_int>() as libc::socklen_t,
            );
        }
        let mut got: libc::c_int = 0;
        let mut len = std::mem::size_of::<libc::c_int>() as libc::socklen_t;
        // SAFETY: `got`/`len` are valid for writes of the sizes passed.
        let rc = unsafe {
            libc::getsockopt(
                fd,
                libc::SOL_SOCKET,
                opt,
                &mut got as *mut _ as *mut libc::c_void,
                &mut len,
            )
        };
        (rc == 0 && got > 0).then_some(got as u64)
    }

    pub fn fd_of(s: &impl AsRawFd) -> i32 {
        s.as_raw_fd()
    }

    #[cfg(any(target_os = "linux", target_os = "android"))]
    pub fn tcp_retrans(fd: i32) -> Option<u64> {
        // SAFETY: zeroed `tcp_info` is a valid all-integers struct; the kernel fills `len` bytes.
        let mut info: libc::tcp_info = unsafe { std::mem::zeroed() };
        let mut len = std::mem::size_of::<libc::tcp_info>() as libc::socklen_t;
        let rc = unsafe {
            libc::getsockopt(
                fd,
                libc::IPPROTO_TCP,
                libc::TCP_INFO,
                &mut info as *mut _ as *mut libc::c_void,
                &mut len,
            )
        };
        (rc == 0).then_some(info.tcpi_total_retrans as u64)
    }

    #[cfg(not(any(target_os = "linux", target_os = "android")))]
    pub fn tcp_retrans(_fd: i32) -> Option<u64> {
        None
    }

    pub fn cpu_seconds() -> Option<f64> {
        // SAFETY: zeroed rusage is valid; getrusage fills it.
        let mut ru: libc::rusage = unsafe { std::mem::zeroed() };
        if unsafe { libc::getrusage(libc::RUSAGE_SELF, &mut ru) } != 0 {
            return None;
        }
        let tv = |t: libc::timeval| t.tv_sec as f64 + t.tv_usec as f64 / 1e6;
        Some(tv(ru.ru_utime) + tv(ru.ru_stime))
    }
}

#[cfg(windows)]
mod imp {
    use std::os::windows::io::AsRawSocket;

    use windows::Win32::Networking::WinSock::{
        getsockopt, setsockopt, SOCKET, SOL_SOCKET, SO_RCVBUF, SO_SNDBUF,
    };

    pub fn set_buf(sock: usize, recv: bool, bytes: u32) -> Option<u64> {
        let opt = if recv { SO_RCVBUF } else { SO_SNDBUF };
        let s = SOCKET(sock);
        let v = (bytes as i32).to_ne_bytes();
        let mut got = [0u8; 4];
        let mut len: i32 = 4;
        // SAFETY: a live socket handle; 4-byte int buffers with matching lengths.
        unsafe {
            setsockopt(s, SOL_SOCKET, opt, Some(&v));
            let rc = getsockopt(
                s,
                SOL_SOCKET,
                opt,
                windows::core::PSTR(got.as_mut_ptr()),
                &mut len,
            );
            let n = i32::from_ne_bytes(got);
            (rc == 0 && n > 0).then_some(n as u64)
        }
    }

    pub fn fd_of(s: &impl AsRawSocket) -> usize {
        s.as_raw_socket() as usize
    }

    pub fn tcp_retrans(_s: usize) -> Option<u64> {
        None
    }

    pub fn cpu_seconds() -> Option<f64> {
        None
    }
}

/// Asks for `bytes` of send and receive buffer on a UDP socket; returns the granted receive size.
pub fn udp_buffers(sock: &UdpSocket, bytes: u32) -> Option<u64> {
    #[cfg(any(unix, windows))]
    {
        let fd = imp::fd_of(sock);
        let _ = imp::set_buf(fd, false, bytes);
        imp::set_buf(fd, true, bytes)
    }
    #[cfg(not(any(unix, windows)))]
    {
        let _ = (sock, bytes);
        None
    }
}

/// The TCP stack's own count of segments this socket retransmitted.
pub fn tcp_retransmits(s: &TcpStream) -> Option<u64> {
    #[cfg(any(unix, windows))]
    {
        imp::tcp_retrans(imp::fd_of(s))
    }
    #[cfg(not(any(unix, windows)))]
    {
        let _ = s;
        None
    }
}

/// User + system CPU seconds this process has used so far.
pub fn process_cpu_seconds() -> Option<f64> {
    #[cfg(any(unix, windows))]
    {
        imp::cpu_seconds()
    }
    #[cfg(not(any(unix, windows)))]
    {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cpu_and_buffers() {
        let sock = UdpSocket::bind("127.0.0.1:0").unwrap();
        let got = udp_buffers(&sock, 1 << 20);
        assert!(got.is_some());
        #[cfg(unix)]
        {
            let mut x = 0u64;
            for i in 0..5_000_000u64 {
                x = x.wrapping_add(i * i);
            }
            assert!(x > 0);
            assert!(process_cpu_seconds().unwrap() > 0.0);
        }
    }

    #[test]
    fn tcp_retransmits_known_on_linux_only() {
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let c = TcpStream::connect(l.local_addr().unwrap()).unwrap();
        let r = tcp_retransmits(&c);
        if cfg!(any(target_os = "linux", target_os = "android")) {
            assert_eq!(r, Some(0));
        } else {
            assert_eq!(r, None);
        }
    }
}
