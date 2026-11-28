# Installing Zig and Verifying Your Toolchain

## Problem

You want to start programming in Zig. You need to download it, install it, and make sure everything works before writing any code.

## Solution

There are two ways to install Zig: using a package manager (easiest) or downloading manually (for specific version control).

### Option A: Package Managers (Recommended)

The easiest way to install Zig is through your system's package manager. For a complete list of options, see the [official Zig package manager guide](https://github.com/ziglang/zig/wiki/Install-Zig-from-a-Package-Manager).

**macOS (Homebrew):**
```bash
brew install zig
```

**Linux (various):**
```bash
# Ubuntu/Debian (via snap)
snap install zig --classic --beta

# Arch Linux
pacman -S zig

# Fedora
dnf install zig

# Nix
nix-env -i zig
```

**Windows:**
```powershell
# Using winget
winget install zig.zig

# Using Scoop
scoop install zig

# Using Chocolatey
choco install zig
```

Package managers may install a different Zig release. Continue to [Step 3: Verify Installation](#step-3-verify-installation) and use the [manual download](#option-b-manual-download) if the result is not 0.17.0.

---

### Option B: Manual Download

If you need a specific version (like 0.17.0 for this cookbook) or your package manager doesn't have Zig, download it manually.

#### Step 1: Download Zig

Choose **0.17.0**, the version used by this cookbook, from the [official Zig downloads](https://ziglang.org/download/). Select the archive for your operating system and CPU.

- **Linux** — Run `uname -m`. For `x86_64`, download `zig-x86_64-linux-0.17.0.tar.xz`. For `aarch64`, download `zig-aarch64-linux-0.17.0.tar.xz`.
- **macOS** — Choose `zig-aarch64-macos-0.17.0.tar.xz` for Apple Silicon or `zig-x86_64-macos-0.17.0.tar.xz` for Intel.
- **Windows** — Choose the ZIP for your CPU, such as `zig-x86_64-windows-0.17.0.zip`.

#### Step 2: Extract and Add to PATH

**Linux**

Open a terminal in the directory containing the download. Install Zig under your home directory so you can keep several versions side by side without `sudo`. The cookbook's `build.sh` looks for version 0.17.0 here. On x86_64 or aarch64, run

```bash
mkdir -p "$HOME/.zig/0.17.0/files"
tar -xf "zig-$(uname -m)-linux-0.17.0.tar.xz" \
    -C "$HOME/.zig/0.17.0/files" --strip-components=1
export PATH="$HOME/.zig/0.17.0/files:$PATH"
```

For another Linux architecture, use the filename you downloaded in the `tar` command. For a shared installation, an administrator can install the complete distribution in a root-owned directory such as `/opt/zig-0.17.0` and link `/usr/local/bin/zig` to `/opt/zig-0.17.0/zig`.

**macOS**

From the download directory, run the following on Apple Silicon. On an Intel Mac, use `zig-x86_64-macos-0.17.0.tar.xz` in the `tar` command.

```bash
mkdir -p "$HOME/.zig/0.17.0/files"
tar -xf zig-aarch64-macos-0.17.0.tar.xz \
    -C "$HOME/.zig/0.17.0/files" --strip-components=1
export PATH="$HOME/.zig/0.17.0/files:$PATH"
```

On Linux and macOS, the `export` line makes `zig` available in the current terminal. Add that same line to `~/.bashrc` for Bash or `~/.zshrc` for Zsh to use it in future interactive shells.

**Windows:**
1. Extract the ZIP file to `C:\zig\`
2. Add `C:\zig\` to your PATH environment variable
3. Restart your terminal

---

### Step 3: Verify Installation

Run these commands to verify Zig is installed correctly:

```bash
# Check version
zig version
# Must output: 0.17.0 for these examples

# Check environment
zig env
# Shows paths and configuration
```

### Step 4: Test Your Installation

Save the complete file below as [`verify.zig`](../../code/00-bootcamp/verify.zig). The `builtin` module describes the compiler running the test. The test passes its version string to `expectEqualStrings`, with the expected string first and the actual string second.

```zig
{{#include ../../code/00-bootcamp/verify.zig}}
```

From the directory where you saved the file, run

```bash
zig test verify.zig
```

With Zig 0.17.0, the last line reads `All 1 tests passed.`

## Discussion

### Understanding `zig version`

When you run `zig version`, you'll see output like:
```
0.17.0
```

This tells you exactly which version of Zig you're running. This matters because Zig is still evolving, and different versions have different features and APIs.

### Understanding `zig env`

Run `zig env` to see which installation your shell selected. For the per-user installation above, `.zig_exe` should end in `/.zig/0.17.0/files/zig` and `.version` should be `"0.17.0"`. The `.std_dir` field shows where the standard library lives, and `.global_cache_dir` shows where Zig caches build artifacts.

### Code Formatting with `zig fmt`

Zig includes an opinionated code formatter. You don't need to debate formatting styles - just use `zig fmt`:

```bash
# Format a single file
zig fmt myfile.zig

# Format all .zig files in current directory
zig fmt .

# Check if files are formatted (useful for CI)
zig fmt --check .
```

The formatter expects:
- 4-space indentation
- Opening braces on the same line
- Trailing commas in multi-line lists
- Consistent spacing

Save this example as [`point.zig`](../../code/00-bootcamp/point.zig). A `struct` groups named fields into a single value. The declaration gives the type the name `Point` and gives each coordinate the type `i32`, a signed 32-bit integer. Writing `Point{ .x = 10, .y = 20 }` sets both fields. The test reads them back with `p.x` and `p.y`.

```zig
{{#include ../../code/00-bootcamp/point.zig}}
```

Try changing the indentation of a field, then run `zig fmt point.zig`. Open the file to see the restored indentation. Run `zig test point.zig` to check the coordinates. The last line reads `All 1 tests passed.`

**Pro tip**: Set up your editor to run `zig fmt` on save. This keeps your code clean automatically.

### Build Modes

Zig has four build modes.

- **Debug**: Default mode, all safety checks, easier debugging
- **Safe**: Optimized but keeps safety checks
- **Fast**: Maximum speed, some safety disabled
- **Small**: Smallest binary size

For learning, stick with Debug mode (the default).

### Common Commands Quick Reference

```bash
# Version and environment
zig version              # Show Zig version
zig env                  # Show environment settings

# Code formatting
zig fmt file.zig         # Format a file
zig fmt .                # Format all files in current directory
zig fmt --check .        # Check formatting without modifying

# Compilation and running
zig run file.zig         # Compile and run a program
zig build-exe file.zig   # Compile to executable
zig build-lib file.zig   # Compile to library
zig test file.zig        # Run tests

# Build system
zig build                # Run build.zig script
zig init             # Create a new executable project
zig init             # Create a new library project
```

### Troubleshooting

**Problem**: `zig: command not found`
- **Solution**: Zig isn't in your PATH. Double-check [Step 2: Extract and Add to PATH](#step-2-extract-and-add-to-path).

**Problem**: `zig version` shows old version
- **Solution**: You have multiple Zig installations. Check `which zig` (Unix) or `where zig` (Windows) to see which one is being used.

**Problem**: Tests fail with weird errors
- **Solution**: Make sure you're using Zig 0.17.0. Earlier versions have different APIs.

**Problem**: Editor doesn't recognize Zig
- **Solution**: Install the Zig Language Server (ZLS) for your editor. See [zigtools.org](https://zigtools.org/) for setup.

## See Also

- [Recipe 0.3: Your First Zig Program](03-hello-world.md) - Now that Zig is installed, write your first program
- [Recipe 0.14: Projects, Modules, and Dependencies](14-projects-modules-dependencies.md) - Using `zig init` and `build.zig`

For more toolchain tests, including how to inspect the target and build mode in code, see [`code/00-bootcamp/recipe_0_2.zig`](../../code/00-bootcamp/recipe_0_2.zig) in the repository.
