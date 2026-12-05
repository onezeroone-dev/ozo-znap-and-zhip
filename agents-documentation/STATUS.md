# Status: resume here

Last handoff: 2026-12-04

Onboarding. The project has been read end to end (script, spec, cron file,
config example, build script, README) and the agent documentation and an
onboarding plan have been written. No code or project docs have been changed.
A first read already shows correctness bugs that matter for a backup tool:
target-side snapshot retention looks at the wrong dataset, retention counts
are compared as strings, and errors are swallowed so cron always sees success.
These are listed as preliminary findings in the plan and must be confirmed in
the M2 review. There is no automated test suite (critical under the testing
standard).

## Blocker

None for reading and review. Linting and testing need a Linux environment
with `shellcheck`, `bats`, `rpmlint` and `rpmbuild`; none is installed on the
workstation yet (see KNOWLEDGE.md). The human needs to choose where these run.

## Next steps

1. Ask the human to review and approve
   [plans/ozo-znap-and-zhip-onboarding-plan-1.md](plans/ozo-znap-and-zhip-onboarding-plan-1.md).
   If they want changes, write variant 2 rather than editing variant 1 after approval.
2. Ask the human where linting and tests should run (options in the plan,
   section 4.3): a throwaway AlmaLinux 9/10 VM, a container, or the existing
   WSL Debian 13 with `shellcheck` and `bats` installed. Don't install anything
   on the workstation or WSL without their yes.
3. Start M2 (initial code review) per plan section 2: run `shellcheck -s bash
   ozo-znap-and-zhip.sh ozo-rpmbuild.sh` and `rpmlint ozo-znap-and-zhip.spec`,
   then confirm or reject each preliminary finding in plan section 2.3 and write
   the review grouped must fix / should fix / consider.
4. Bring in PaulBlart for the root-to-root SSH trust model and the `zfs recv -p`
   property risk (plan section 2.4) once M2's findings are written up.

## Done but unverified

- Nothing executable was changed. Preliminary findings in the plan come from
  reading the code; none has been reproduced on a ZFS system yet.

## Open questions

- Where should lint and tests run (VM, container or WSL)?
- Is the tool meant for zvols only (as the code's create path implies), or for
  ZFS filesystems too (as the README overview says)?
- Is `Europe/London` in snapshot names deliberate?
- Are there live deployments whose target pool may already be filling because
  target-side pruning never ran? If so, check `zfs list -t snapshot` on the
  target before anything else.
- **Linux lab VM (forthcoming):** the human plans to set up a Hyper-V VM running Linny's recommended distribution, as a place to build, lint and test Linux work, much like the Windows lab VMs. Before relying on it, check with the human whether it's available. (Noted 2026-12-04.)
