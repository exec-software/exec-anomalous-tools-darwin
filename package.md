# anomalous-tools-darwin

Darwin Mach-O inspection and policy tests. This unit mounts at `tools/darwin` in
[Anomalous](https://github.com/exec-software/exec-anomalous).

## Build and test

Run `./setup.sh` in the Anomalous root to fetch the reviewed
revisions. The root supplies the workspace, toolchain selection and integration
targets. Follow its prerequisites for the selected target. To try local changes,
select the tested revision in the mount and run these commands from this
unit’s directory. Version `v1-rc.3` requires the parent’s 450-byte fixture,
GNU `as` and `objcopy`, and `vessels/darwin-veil` version `v1-rc.3`.
The [guest test](README.md#run-the-program) also requires QEMU and the
pinned Ny SDK.

```sh
../../djinn run -- darwin-image-inspect
../../djinn run -- darwin-veil-policy
```

## Package the source

Use the [Execute Starter Kit](https://github.com/exec-software/exec/blob/b1544f1ca078d34c90cca51ac9e07c5f2b9795e1/docs/projects.md)
with `KIT` set to its absolute checkout path. Inspection, checking and
source packaging work in a standalone clone. The build and test recipes
use the commands above.

```sh
"$KIT/.execute/djinn.an" inspect --project "$PWD"
"$KIT/.execute/djinn.an" check --project "$PWD"
"$KIT/.execute/djinn.an" package --project "$PWD"
```

The initial commit preserves the exact [original source tree](https://github.com/exec-software/exec-anomalous/tree/bf6f6efb24af3ba1030d6426e3b54ba278bbeab0/tools/darwin).
Earlier changes remain in the [Anomalous history](https://github.com/exec-software/exec-anomalous/commits/bf6f6efb24af3ba1030d6426e3b54ba278bbeab0/tools/darwin).
