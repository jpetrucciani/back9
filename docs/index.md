---
layout: home

hero:
  name: back9
  text: Plan 9-style compute, /nix/store, and /net borrowing
  tagline: Four compact, zero-dependency tools written in Tektite — fore, wedge, hook, and back9-stub (958 KiB–2.5 MiB static musl ELFs on Linux; native Mach-O on aarch64-darwin).
  image:
    src: /back9.svg
    alt: back9
  actions:
    - theme: brand
      text: Getting Started
      link: /getting-started
    - theme: alt
      text: Use Cases
      link: /use-cases
    - theme: alt
      text: Architecture
      link: /architecture
    - theme: alt
      text: Formal Verification
      link: /VERIFICATION

features:
  - title: fore — Remote Compute, Local Filesystem
    details: Borrow remote CPU, RAM, and GPU while editing and building your local $PWD over a confined 9P2000.L filesystem and binary back9-mux.
    link: /fore
  - title: wedge — Hot-Inject /nix/store Into Pods
    details: Expose only a requested Nix closure into scratch or distroless Kubernetes pods via read-only 9P2000.L, EphemeralContainers, and WebSocket /exec.
    link: /wedge
  - title: hook — Borrow Remote /net for One Command
    details: Tunnel L3 IPv4/TCP/UDP packets over back9-mux with RFC 1071 verification and zero-CAP_NET_ADMIN userspace egress forwarding.
    link: /hook
  - title: back9-stub — Tiny Static Sidecar (~982 KiB)
    details: Speaks binary back9-mux directly over stdin/stdout with zero open ports, zero daemon, and automatic mount-tier negotiation (9p, FUSE, or Tier-3 materialization).
    link: /back9-stub
---
