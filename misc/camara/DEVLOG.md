# open5gs-camara — development log

Working notes to resume work. Design and scope: [PLAN.md](PLAN.md) · usage: [README.md](README.md) ·
presenting: [demo/POC-RUNBOOK.md](demo/POC-RUNBOOK.md) · conformance: [CONFORMANCE.md](CONFORMANCE.md).

## Current state (end of 2026-11-20)

- **Branch:** `camara-demo` (local dev; also pushed to `origin` = edmiand/open5gs as a backup). **No PR**: local
  development stage. 12 commits on top of `main` (`c5bd0b6a2` … `e668a988f`, plus this log).
- **Gateway:** v0.8.0, systemd `open5gs-camara.service` active on `0.0.0.0:8090` (Hypercorn, HTTP/1.1 + h2c).
- **Tests:** 169 unit tests pass (`.venv/bin/python -m pytest`). Conformance: 483 ✅ / 15 ⚠️ / 0 ⛔ / 2 ➖ of 500
  CAMARA test-definition scenarios.
- **Lab:** `./demo/preflight.sh` all green (UE `imsi-999700000000001` / `+99970000001`, IP 10.45.0.12, CM-CONNECTED;
  gNB on N2; event sink on :9099).
- **Architecture page** (private, share via its menu): https://claude.ai/artifact/XwGBDwCBrA3ReJKTreT5DH

### APIs served (versions = CAMARA releases pinned in `specs/`)

| Story | API | Version | Repo@tag |
|---|---|---|---|
| 1 Identity | Number Verification | 2.1.1 | NumberVerification@r4.2 |
| 1 Identity | Device Identifier | 0.4.0 | DeviceIdentifier@r3.5 |
| 1 Identity | Device Swap | 1.1.0 | DeviceSwap@r4.3 |
| 2 Location | Device Roaming Status + Subscriptions | 1.2.0 / 0.9.0 | DeviceRoamingStatus@r2.3 |
| 3 Quality | Quality on Demand, QoS Profiles | 1.2.0 / 1.2.0 | QualityOnDemand@r4.3, QoSProfiles@r1.2 |
| 3 Quality (opt.) | Connectivity Insights + Application Profiles | 0.7.0 / 0.6.0 | ConnectivityInsights@r4.3, ApplicationProfiles@r2.3 |
| extra | SIM Swap + Subscriptions | 2.2.0 / 0.4.0 | SimSwap@r4.3 |

## Resume checklist

1. **Before presenting (2026-11-21):**
   - Start the sink with `python3 misc/camara/demo/sink.py` in its own terminal.
   - Run `./misc/camara/demo/preflight.sh` and fix whatever it reports.
   - If the UE went idle overnight: restart `nr-ue` on the UERANSIM host (192.168.64.3).
   - If swap history has rehearsal residue: `.venv/bin/python tools/lab_swap.py reset-history`.
2. Present with `./misc/camara/demo/stories.sh` (all three stories in sequence) or by hand from `demo/POC-RUNBOOK.md`: Story 1 → 2 → 3. Story 3 goes **last**; afterwards restart `nr-gnb` + `nr-ue`.
3. Not yet seen live: **Story 1 device step (1b)** on the UERANSIM host (`curl --interface uesimtun0 …/oauth2/authorize`).
   Rehearse with `./demo/story1-identity.sh` (no QoD, the gNB stays up).
4. After the presentation, pick up the open decisions below.

## Open decisions / backlog

| Item | Status | Notes |
|---|---|---|
| Story 3 RAN | **user deciding** | UERANSIM's gNB drops N2 on `PDUSessionResourceModifyRequest` → QoD verified in the core only (UERANSIM issue #344: the maintainer confirms Modify isn't supported). Researched 2026-11-20, see "RAN options for Story 3" below. |
| ES256 + JWKS token signing | deferred (recommended) | Lets the EQTY gateway verify `id_token` (`sub`, `amr=network`) itself, like a real carrier. ~0.5 d. |
| Gateway audit log | deferred (recommended) | client, API, hashed subject, result, `x-correlator`; EQTY passes its decision id as `x-correlator`. ~0.5 d. |
| Signed API responses | not recommended | Not CAMARA; no carrier offers it. |
| EQTY gateway mock | not now (user) | POC is a manual curl run. |
| Connectivity Insights netem run | pending (needs sudo) | `NETEM=1 ./demo/05-connectivity-insights.sh` |
| iperf3 throughput KPIs | optional | `sudo apt install iperf3` on the VM, `iperf3 -s` on the UE host, `ci.iperf_enabled: true`. |
| Kuma monitor for the gateway | optional | `kuma-push-camara.sh` + `~/.config/open5gs-camara-kuma.env` + cron. |
| Story 1 decision flow | decided: **flow B** | NV 3-legged (1 redirect) → Device Identifier `match-identifier` 2-legged by verified MSISDN → Device Swap `check`. |

## RAN options for Story 3 (researched 2026-11-20, not yet tested)

1. **OAI gNB + nrUE in RFsimulator** (software-only): the first candidate. Source on GitHub:
   **https://github.com/duranta-project/openairinterface5g** (branch `develop`, primary; `openairinterface/openairinterface5g`
   is a read-only mirror of it). Checked 2026-11-20: the gNB decodes `PDUSessionResourceModifyRequest` incl.
   QosFlowAddOrModify/Release lists (`openair3/NGAP/ngap_gNB_handlers.c`, `rrc_gNB_process_NGAP_PDUSESSION_MODIFY_REQ`);
   nrUE PDU Session Modification + UL QoS-flow matching merged in PR #432 (2026-10-09). Open: PR #831 (E1AP DRBs on modify,
   only matters for a split CU-CP/CU-UP setup; use a monolithic gNB) and PR #1131 (nrUE initial QoS rules). Not yet tested with
   Open5GS here; check that it builds/performs on the target host's architecture. Spike: ~0.5–1 d.
   Setup prompt for a Claude session on VM2: `lab/OAI-VM2-SETUP-PROMPT.md` (OAI UE uses spare SIM 999700000000002 / +99970000002).
2. **srsRAN Project gNB + srsUE over ZMQ**: needs `qos.yml` entries for the 5QIs used (3 and 4). Modify support with srsUE
   is not confirmed. Fallback.
3. **OMEC gnbsim**: PDU session modification merged Sep 2026 (PR #520); generates UL user-plane traffic; validated on
   SD-Core, not Open5GS. A profile-driven test tool, not a persistent UE with a tun interface → proves the signalling, not a
   live video demo.
4. **Patch UERANSIM** (gNB: answer PDU Session Resource Modify; UE: accept the NAS modification command): keeps the
   current setup; est. 1–2 d C++; risky.
5. **Amarisoft** (commercial): known to work, costs money.

## Lab changes outside the repo (to know / undo)

- `install/etc/open5gs/pcf.yaml`: `qos_profiles` QOS_E→5QI 3, QOS_S/M/L→5QI 4 (copy in `lab/pcf-qos-profiles.yaml`).
  The PCF was restarted (restarting it drops policy contexts, so the UE must re-attach).
- `subscribers` `999700000000001`: MSISDN `99970000001` (set by the user); flowless PCC rules for 5QI 3 and 4
  (`tools/seed_pcc_rules.py`).
- `subscribers` `999700000000002`: spare SIM cloned from …001 with no MSISDN (`tools/lab_swap.py add-spare`).
- Gateway-owned Mongo collections (`camara_*`): events, snapshots, QoD sessions, subscriptions, app profiles, auth codes,
  used tokens, overrides, roaming state. Swap history was reset on 2026-11-20 (rehearsal residue).
- `/etc/systemd/system/open5gs-camara.service` (installed by the user with `setup.sh --install-service`).
- `config.yaml` (git-ignored, mode 600): JWT signing key, `demo-app` and `guardian` secrets. Backup before the
  `guardian` client was added: `config.yaml.bak-20261126-160519` (git-ignored, mode 600).
- **Tailscale Funnel** on the existing userspace node `open5gs-vm1` (2026-11-26): `/oauth2/token`, `/device-identifier`,
  `/device-swap` (+ `/device-roaming-status` on 2026-11-27) published at `https://open5gs-vm1.tail5ec2cb.ts.net` for Guardian (guardian.dev). Tailnet policy got
  node attribute `funnel` for `tag:open5gs-vm1`. Undo: `tailscale funnel reset` (see README → Operations).
- **CAMARA attestor in front of the gateway** (2026-11-29, EQTY attestation Option 2, code in `~/mobile-agent/camara-attestor`,
  branch `feat/camara-attestor`). `camara-attestor.service` on 127.0.0.1:8091 runs in attest mode, signing with the user's
  demo Guardian key (`/etc/camara-attestor/attestor.env`, root-only). All 4 Funnel paths now go to :8091 (it passes CAMARA calls
  through unchanged), plus a new `/integrity` path. The user's copy of the agent's read token is in `~/camara-rollback/read-token`
  (0600), and the pre-change Funnel status is in `~/camara-rollback/funnel-status-*.txt`. Undo: point the 4 paths back
  to :8090, then `tailscale funnel --https=443 --set-path /integrity off` and
  `sudo ~/mobile-agent/camara-attestor/install.sh mode passthrough`.
- `~/.local/bin/tailscale`: a wrapper for the user-level tailscaled (passes `--socket`), so plain `tailscale` works.

## Gotchas learned

- Open5GS SBI is **h2c only**: httpx needs `http1=False, http2=True`. The PCF calls back over h2c → Hypercorn, not uvicorn.
- NRF discovery as an AF hides UDM (`allowedNfTypes`) → health uses `nnrf-nfm` listings.
- The BSF binding has **no SUPI/GPSI** (only the PCF endpoint) → IP→SUPI comes from SMF `/pdu-info`.
- The PCF needs a PCC rule with the same 5QI on the subscriber, else 403. Flowless rules are skipped at PDU setup.
- Restarting the PCF drops SM policy contexts → app-session 404 until the UE re-establishes its PDU session.
- UERANSIM: the gNB drops N2 on a QoS-flow modify; it can't roam; after a gNB restart the UE can stay CM-IDLE and
  unreachable (restart `nr-ue`).
- VM-local traffic to `10.45.0.1` is MASQUERADEd (`-s 10.45.0.0/16 ! -o ogstun`) → a UE can't be faked from the VM;
  real UE traffic arrives on `ogstun` with its own IP.
- No passwordless sudo: the user restarts the service. For testing new code without a restart, run a second
  instance on a spare port with a scratch config (`listen.port` and `qod.callback_base` changed). **:8091 is the
  CAMARA attestor now**, so use another port (e.g. :18090).
- Open5GS NFs have no boot unit: after a VM1 reboot run `~/open5gs/open5gs-ctl.sh start`. The gateway, mongod,
  netconf, the attestor and tailscaled (user service, linger) come back on their own. If the network was late at boot,
  the attestor may be left failed; restart it (a unit fix is pending).
- Demo runs leave swap events → `lab_swap.py reset-history` before presenting.
- CAMARA test definitions sometimes differ from the OpenAPI error lists (e.g. QoD duration → `INVALID_ARGUMENT`);
  we follow the test definitions.

## Session log

- **2026-11-19:**
  - Research: no CAMARA-on-Open5GS project exists; free5GC NEF has no CAMARA code upstream → chose a sidecar on Open5GS.
  - Plan written (`PLAN.md`).
  - Phase 0: foundations, resolver, auth, health.
  - Phase 1: QoS Profiles + QoD; the PCF `qos_profiles` config was added.
- **2026-11-20:**
  - QoD verified live in the core (5QI 3 flow, expiry); found the UERANSIM N2 issue.
  - Phase 2: SIM/Device Swap + subscriptions.
  - Phase 3: Number Verification with network-based auth.
  - Phase 4: Roaming Status + subscriptions.
  - Phase 5: Connectivity Insights + Application Profiles.
  - Phase 6: run-all, Postman, conformance review (390 scenarios, about a dozen gaps fixed, rate limiting), Kuma script.
  - Architecture page published.
  - User gave the EQTY user stories → Device Identifier v0.4.0, story scripts, preflight, runbook; rehearsal fixes.
  - Branch pushed to the fork as a backup; no PR (local dev).
- **2026-11-21 … 11-26:**
  - Story 2: USA is the approved country, Germany is not. Branch pushed.
  - OAI gNB + nrUE (RF simulator) brought up on `192.168.64.6` by a separate session; nrUE deregistration ngKSI fixed
    there. It currently uses IMSI …001 (IMEISV `3528820000010101`, "Lab Field Unit"), so Device Swap for `+99970000001`
    reports `swapped: true` and the UERANSIM IMEI no longer matches.
  - Guardian gateway with a CAMARA plugin at `192.168.64.7`: per model call, token → Device Identifier
    `match-identifier` by IP and by phone. Demo shortcut: the UE IP comes from a header (VM1 NATs UE traffic).
  - Dedicated `guardian` client; Tailscale Funnel publishes only the paths Guardian uses (README → Operations).
- **2026-11-27:**
  - Roaming-gated LLM calls (Guardian plugin `custom.camara.roaming_policy`): home 999/70 and US (domestic) and CA
    (international) allowed, DE denied (`roaming_not_allowed`), unknown → `roaming_status_unknown`. Travel = the lab
    override. Tested on lab .7 in observability, then enforcement: DE refused while UE ping/curl kept working.
  - `guardian` client got `device-roaming-status:read`; Funnel publishes `/device-roaming-status`. Dashboard on .6
    uses `demo-app` for the travel control (roadmap: a dedicated 2-scope client).
  - Wrong-SIM finding: the AMF keeps a UE context (and its PEI) after the UE leaves, so a phone-only
    `match-identifier` for a departed SIM answers from stale data; phone + IP was not cross-checked.
    → Resolver now resolves every identifier and returns 422 `IDENTIFIER_MISMATCH` when they disagree.
- **2026-11-29:**
  - EQTY CAMARA attestation Option 2. This session built the attestor (phase 1); guardian built the plugins (identity v0.5.0,
    roaming v0.2.0); ueransim built the agent's pull (phase 3). Phase 4 steps 1–4 are live: attest mode with the user's
    demo key, Funnel through :8091, and the agent merges signed "Network evidence" per turn. guardian.dev exports verify
    with two signers.
  - The gateway itself is unchanged (still d07306971).
  - Secret slip: the JWT `signing_key` from `config.yaml` was printed in a session transcript (a `sed` of the
    `auth:` block). It wasn't shared. The user accepted keeping it for the first demo; rotation is due right after,
    with the service-user key swap.
  - After the demo, each on the user's go:
    - put the Guardian service user's key into `attestor.env`;
    - rotate the JWT key;
    - optionally turn on the attestor registrar;
    - fix the attestor unit's start-retry and silence its logging of every signature.
- **2026-12-01:**
  - QoD end to end with the OAI gNB/UE: QOS_M 60 s with applicationServer 0.0.0.0/0 reaches AVAILABLE in about 0.6 s.
    Release at expiry crashed the unpatched OAI gNB (get_drb assert); with ueransim's OAI fix the full add/release
    cycle is clean and N2 stays up. Gateway unchanged.
  - Attestor contract v0.9.2 (guardian's repo):
    - the attestor signs with its own Ed25519 key, DID `did:key:z6Mkne5k6t1xHqnUPQpUfp7ZbaQdau1P7KCogfckvwHP6BSY`,
      created with `install.sh key`;
    - registration makes one graph per turn under `5e1d7590-24c9-4745-bc4f-d2113633aef1`;
    - the code is pushed on `feat/camara-attestor` (623017a) but not deployed; the live attestor still signs with
      the demo key and the registrar is off;
    - the service-user key is no longer needed.
  - Later on 2026-12-01: the v0.9.2 switch-over went live at about 16:35Z. 623017a signs with `local_persistent`
    (z6Mkne5k…) and the registrar is on. The Funnel `/integrity` path is gone, and the agent's read token is revoked.
  - Contract v0.11 (network evidence names) went live at 21:21:41Z, from mobile-agent `feat/camara-attestor-v0.11`
    (568506d). `attestor.env` gained `CAMARA_OPERATOR_PLMN=999-70`.
    - Nodes are named `T<n> · device match`, `T<n> · SIM match` and `T<n> · roaming`, plus the Credential
      `T<n> Network` and the check `T<n> CAMARA check`. `<n>` comes from `X-Lineage-Turn-Index`. Without a usable
      index, the first 8 chars of the turn ID replace `T<n>`.
    - Each manifest also names the attestor's DID: "CAMARA attestor · operator network 999-70".
    - The guardian.dev check passed (test graph 4fd26db4…, `tools/camara-phase0/p11_did_name.py`), and so did
      ueransim's step 6 live chat (graph b1db850b…). v0.11 is closed.
    - Rollback: `install.sh install` from `feat/camara-attestor` (623017a).
    - Optional, not deployed: a12505f logs each manifest's name prefix and warns when a turn falls back.
    - Still pending: rotating the gateway's JWT `signing_key`.
- **2026-12-02:**
  - Contract v0.10 (QoD, `/priority`) attestor part deployed from mobile-agent `feat/camara-qod-trigger` (b0a6df7, local only, no push).
    - `POST /qod/v1/trigger` on the attestor (:8091), published through Funnel. The caller's own bearer is sent to the gateway's
      session create, so the gateway's token check is the check; 401 otherwise. It signs a start and an end record into a
      per-turn QoD graph under `CAMARA_QOD_GRAPH_ID` (f14c2dac…, child of the project graph); the end is a second upload, no new PUT.
    - Each QoD step has one small input Document (eqty_sdk needs a computation input): "T<n> QoD request" / "T<n> QoD status".
    - The `guardian` client got `quality-on-demand:sessions:create` and `:read` (read is needed to poll the session with the same token).
      Backup `config.yaml.bak-20261202-163542`. Gateway code unchanged.
    - Live test by hand: failed outcome (unknown IP) and a 60 s QOS_M started, AVAILABLE in 0.5 s, end record at expiry. Two test graphs
      (agent `live-test-open5gs`) remain under the QoD parent.
    - Not yet done: the QoD plugin on guardian (their side), agent pull (ueransim), a live `/priority` chat. The UE IP changed to 10.45.0.30.
    - Rollback: `install.sh install` from `feat/camara-attestor-v0.11`, remove the Funnel path, unset `CAMARA_QOD_GRAPH_ID`.
