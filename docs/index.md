---
layout: home

hero:
  name: back9
  text: Plan 9-style compute, /nix/store, and /net borrowing
  tagline: Eight compact, zero-dependency tools written in Tektite — fore, wedge, hook, chip, slice, fairway, scramble, and back9-stub (1.1–2.5 MiB static musl ELFs on Linux; native Mach-O on aarch64-darwin).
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
    details: Borrow remote CPU, RAM, GPU, or a live Pod/Docker container runtime while editing and building your local $PWD over confined 9P2000.L and back9-mux.
    link: /fore
  - title: wedge — Hot-Inject /nix/store & tekbox Anywhere
    details: Expose only a requested Nix closure plus tekbox (130 built-in Unix applets) into Kubernetes pods, Docker/Podman containers, or bare Linux SSH hosts over read-only 9P2000.L.
    link: /wedge
  - title: hook — Borrow Remote /net for One Command
    details: Tunnel L3 IPv4/TCP/UDP packets over back9-mux with RFC 1071 verification and zero-CAP_NET_ADMIN userspace egress forwarding.
    link: /hook
  - title: chip — Mount Remote Pod & Container Dirs Locally
    details: Reverse fore — mount any Kubernetes pod, Docker/Podman container, or SSH directory locally via rootless FUSE or --pull over 9P2000.L (zero tar).
    link: /chip
  - title: slice — Intercept or Mirror Traffic to localhost
    details: Reverse hook — forward or mirror inbound TCP/HTTP connections from a pod, container, or SSH host to localhost with --header personal intercepts and --fallback.
    link: /slice
  - title: fairway — Plan 9 /k8s FUSE Tree
    details: Mount Kubernetes pods, logs, services, ConfigMaps, and base64-decoded Secrets as local rootless FUSE files (or --snapshot) — inspect clusters with ls, cat, and rg.
    link: /fairway
  - title: scramble — Multi-Pod Fan-Out
    details: Zero-kubectl selector-wide ps, color-tagged logs -f (replacing stern), and WebSocket exec across Kubernetes pods or Docker/Podman containers.
    link: /scramble
  - title: back9-stub — Tiny Static Sidecar (~1.1 MiB)
    details: Speaks binary back9-mux directly over stdin/stdout with zero open ports, zero daemon, and all five modes (fore, wedge, hook, chip, slice).
    link: /back9-stub
---
