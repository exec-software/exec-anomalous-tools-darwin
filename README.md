# Darwin x86-64 checks

This pre-alpha test suite checks Mach-O inspection and Darwin call policy
for [Anomalous](https://github.com/exec-software/exec-anomalous). Its
guest test runs one project-built, static x86-64 executable. The program
checks a failed write, writes ten bytes to standard output, checks the
result and exits with status zero. The separate file inspector can read a
wider range of images. No Apple code, hardware or SDK is required.

The parent workspace mounts this repository at `tools/darwin`, the format
adapter at `crates/macho-adapter` and the Ny service at `vessels/darwin-veil`.
Use a parent revision that pins the tools at `v1-rc.4` and the service at
`v1-rc.3`.
The [package guide](package.md) covers standalone source checks.

## Run the program

Use a Linux x86-64 host with the [build prerequisites](https://github.com/exec-software/exec-anomalous/blob/main/readme.md),
QEMU, GNU binutils and the [pinned guest SDK](https://github.com/exec-software/exec-anomalous/blob/codex/darwin-split-run/docs/optional-runtime.md)
in `runtime/`. Run from the Anomalous root after installing that SDK.

```sh
./setup.sh
./djinn run -- darwin-application-smoke
```

The command checks that the normal kernel excludes the test payloads,
builds a separate disk image, and boots it with 96 and 320 MiB of RAM.
After checking both serial transcripts it prints the captured output once.

```text
anomalous
Darwin x86-64 checked EBADF, wrote 10 bytes and exited with status 0 at 96M and 320M
```

The caller starts at `0x100000168` in ring three. At each SYSCALL it blocks
while a separate [Ny veil](https://github.com/exec-software/exec-anomalous-vessels-darwin-veil/blob/321999e9ec04a32c478c12a4feb7c7ff2a7a5ba8/darwin_veil.ny)
receives the selector and six argument registers. The kernel checks each
write reply before returning to the caller through IRETQ.

1. The caller clears carry and tries `write(-1, message, 10)`. Loading the
   descriptor into EDI leaves `0xffffffff` in RDI. The caller checks for
   carry set, positive `EBADF` (9) in RAX and the original count (10) in
   RDX. The kernel preserves RDX on error and accepts no bytes.
2. Without reloading the pointer in RSI or the count in RDX, the caller
   sets carry and tries `write(1, message, 10)`. It checks for carry clear,
   10 in RAX and zero in RDX.
3. Only after all six checks pass does the caller issue `exit(0)`.
   Any failed check or a return from exit reaches `UD2`.

After releasing both tasks and their mappings, the kernel reports the
captured bytes in hex. The host requires eight boot records followed by
`ready`, `refused`, `held`, `write`, `exit` and `passed` in order before
decoding the output. The `refused` record reports the preserved `rdx`
value of 10. The `write` record reports a `secondary` result of zero.
QEMU's debug-exit status on success is 33.

```sh
# Build and inspect the guest image without starting QEMU.
./djinn run -- darwin-application-image
# Recheck either transcript left by a successful smoke run.
cargo xtask verify-darwin-application-log build/qemu_darwin_application_96M.log
cargo xtask verify-darwin-application-log build/qemu_darwin_application_320M.log
```

The generated program is `build/darwin-application/fixture.macho`. The boot
disk is `build/darwin-application-test.img`. To boot that disk independently,
run the following command. For KVM on a supported Linux host, substitute
`-accel kvm -cpu host` for `-accel tcg -cpu Nehalem`. The kernel verifies
the guest CPU's floating-point save and restore capabilities before entry.

```sh
qemu-system-x86_64 -machine q35 -accel tcg -cpu Nehalem -m 96M \
  -drive format=raw,file=build/darwin-application-test.img,snapshot=on \
  -no-reboot -serial stdio -display none -monitor none \
  -device isa-debug-exit,iobase=0xf4,iosize=0x04
```

## Check the host tools

```sh
./djinn run -- darwin-image-inspect
./djinn run -- darwin-veil-policy
cargo test --locked -p kernel --lib --features darwin_application_test
cargo test --locked -p xtask darwin
```

The first two targets run inside `./djinn check`. Inspection needs Python
3.11 or newer and GNU binutils. It runs without the Ny SDK. The policy
test uses the interpreter and checks the freestanding object's imports.
It reports a skip if the SDK is absent. Building the guest requires the
pinned SDK.

## Inspect an image without executing it

`cargo xtask darwin-fixture-build` writes a 446-byte thin x86-64 Mach-O with a
reserved `__PAGEZERO`, one read-execute `__TEXT` segment and an
`LC_UNIXTHREAD` entry naming an address directly. Its three raw BSD calls
need no library or dynamic linker. The builder checks the image with the
same reader the guest uses before writing the file.

`cargo xtask darwin-image-inspect` reads one image and prints a plan
showing the segments and their protections, the entry, the bytes to copy,
the bytes to present as zero and the reserved address space. It maps nothing,
relocates nothing, resolves nothing and runs nothing. `executed` and `admitted`
are both false.

```sh
work="$(mktemp -d)"
cargo xtask darwin-fixture-build "$work/fixture.macho"
cargo xtask darwin-image-inspect "$work/fixture.macho" | python3 -m json.tool
```

## Why an independent reader matters

The inspection test assembles [the reference program](fixture.s) with
GNU `as` and extracts its text with `objcopy`. Every byte from the Mach-O
entry through the end of the message must match. This lets the assembler
check instruction encodings and branch destinations independently of
the builder. The reference object is never linked into the guest.

When `llvm-readobj` is reachable — on `PATH`, or in the toolchain under
`ANDROID_NDK_HOME`, which ships one — the test compares every segment's
address, size, file extent and both protection words against that reader and
fails on any disagreement. Our report deliberately prints protections as
`r-x` and `---` so the two can be read side by side.

```sh
export ANDROID_NDK_HOME="$HOME/Android/Sdk/ndk/30.0.16248370"
./djinn run -- darwin-image-inspect
```

If the tool is absent, the test reports a skipped comparison and runs the
remaining checks.

## Universal archives

A universal binary holds one thin image per architecture. The inspector
reads the table of contents, selects the x86-64 slice and reports every
architecture in the container.

```json
"universal": {"wide": false, "selected": "x86_64",
              "architectures": [{"cpu_type": "0x1000007", "offset": 4096, ...},
                                {"cpu_type": "0x100000c", "offset": 8192, ...}]}
```

A thin image reports `"universal": null`. The archive header is always
big-endian whatever the slices are, which is the one place in this code where
byte order is not the host's. An archive carrying no slice we admit is refused
by name, as is one with two entries for the same architecture, since selection
would then be ambiguous.

A selected slice must pass the same checks as a thin image.

## What the image says about itself

The report also lists the requested dynamic linker, libraries in declaration
order, install name, platform, minimum OS, SDK and build UUID.

```json
"identity": {"dylinker": "/usr/lib/dyld",
             "dylibs": ["/usr/lib/libSystem.B.dylib"],
             "build": {"platform": 1, "platform_name": "macos",
                       "min_os": "13.0.0", "sdk": "14.1.0",
                       "legacy_command": false},
             "uuid": "000102030405060708090a0b0c0d0e0f"}
```

The inspector never resolves or opens a named dependency. A name cannot
authenticate an image. An absent command reports `null` so it remains distinct
from a stated value of zero. The fixture tests check that the program
requests no linker or libraries.

The older `LC_VERSION_MIN_MACOSX` is read as well as `LC_BUILD_VERSION`, since
an Intel-era binary may carry only the former. Where both appear the modern one
is taken and the legacy one is marked as superseded.

## Refusals

The tests check distinct refusal reasons for an empty archive, an archive
nested in a slice, an archive without a usable architecture, a big-endian
image, another architecture, a non-Mach-O file and a truncated file.
The inspector also checks for inconsistent geometry, including
unaligned or out-of-bounds load commands, virtual room smaller than the file
bytes it must hold, overlapping or out-of-order segments, initial protection
exceeding maximum protection, and an entry outside every executable segment.

`darwin-fixture-build` refuses an existing output path rather than overwriting
it.

## Scope

Only the built-in 446-byte fixture reaches the guest. Files passed to the
inspector stay on the host. The live run covers one bad descriptor and
one successful write. The guest does not support arbitrary
programs, dyld, shared libraries, Mach IPC, arm64 or macOS applications.

See [ADR 0267](https://github.com/exec-software/exec-anomalous/blob/codex/darwin-split-run/docs/adr/0267-check-darwin-bsd-replies-in-the-caller.md)
for the caller checks, [ADR 0266](https://github.com/exec-software/exec-anomalous/blob/codex/darwin-split-run/docs/adr/0266-run-a-static-darwin-program-through-a-ny-veil.md)
for the guest boundary, [ADR 0240](https://github.com/exec-software/exec-anomalous/blob/b4f36e3414de239bf24d31ed68b2d8ebd4077b89/docs/adr/0240-implement-restricted-foreign-abis-ourselves.md)
for the provenance rule, [ADR 0241](https://github.com/exec-software/exec-anomalous/blob/b4f36e3414de239bf24d31ed68b2d8ebd4077b89/docs/adr/0241-admit-a-bounded-thin-mach-o-subset.md)
for the admitted subset, [the notices](https://github.com/exec-software/exec-anomalous/blob/b4f36e3414de239bf24d31ed68b2d8ebd4077b89/notice.md) for credit and terms,
and the [adapter log](https://github.com/exec-software/exec-anomalous/blob/codex/darwin-split-run/notebook/Development/2026-12-27%20Darwin%20Mach-O%20Adapter%20Log.md)
for the measurements.
