#include <mach-o/dyld.h>

#include <cstdint>
#include <cstdlib>
#include <filesystem>
#include <print>
#include <string>
#include <vector>

extern "C" {
#include "Bootstrap.h"
}

extern char **environ;

namespace fs = std::filesystem;

namespace {

constexpr auto usage = "usage: utm-qemu <QEMU arguments>\n"
                       "Runs the ARM QEMU of UTM with no window and no sandbox.\n"
                       "UTM_QEMU_SYSROOT names another folder of UTM libraries.";

fs::path executable_path() {
    std::uint32_t size = 0;
    _NSGetExecutablePath(nullptr, &size);
    std::string raw(size, '\0');
    _NSGetExecutablePath(raw.data(), &size);
    return fs::canonical(raw.c_str());
}

fs::path sysroot_path() {
    if (const char *given = std::getenv("UTM_QEMU_SYSROOT")) {
        return fs::canonical(given);
    }
    return fs::canonical(executable_path().parent_path() / "../../sysroot-macos-arm64");
}

// A value the caller already set wins, so 1 run can pick another backend.
void set_default(const char *name, const std::string &value) {
    setenv(name, value.c_str(), 0);
}

} // namespace

int main(int argc, char *argv[]) {
    if (argc < 2) {
        std::println(stderr, "{}", usage);
        return 1;
    }

    fs::path sysroot;
    try {
        sysroot = sysroot_path();
    } catch (const fs::filesystem_error &error) {
        std::println(stderr, "utm-qemu: the UTM libraries are not there: {}", error.what());
        return 1;
    }
    const fs::path frameworks = sysroot / "Frameworks";
    const fs::path qemu = frameworks / "qemu-aarch64-softmmu.framework" / "qemu-aarch64-softmmu";

    set_default("ANGLE_DEFAULT_PLATFORM", "metal");
    set_default("VK_DRIVER_FILES", sysroot / "share/vulkan/icd.d/MoltenVK_icd.json");
    set_default("RENDER_SERVER_EXEC_PATH", sysroot / "libexec/virgl_render_server");
    // The render server is a child process with no run path of its own.
    set_default("DYLD_FALLBACK_FRAMEWORK_PATH", frameworks);

    const std::string firmware = sysroot / "share/qemu";
    std::vector<const char *> arguments{qemu.c_str(), "-L", firmware.c_str()};
    arguments.insert(arguments.end(), argv + 1, argv + argc);
    const int count = static_cast<int>(arguments.size());
    arguments.push_back(nullptr);

    return startQemuProcess(qemu.c_str(), count, arguments.data(),
                            const_cast<const char **>(environ));
}
