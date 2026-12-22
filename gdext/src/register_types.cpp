#include "gdext_mini.h"
#include "ll_sim_bridge.h"

namespace {

void initialize_ll_sim_module(void* /*userdata*/, GDExtensionInitializationLevel p_level) {
    if (p_level != GDEXTENSION_INITIALIZATION_SCENE) return;
    gdmini::api().init_scene_binds();
    LLSimBridge::register_class();
}

void deinitialize_ll_sim_module(void* /*userdata*/, GDExtensionInitializationLevel p_level) {
    if (p_level != GDEXTENSION_INITIALIZATION_SCENE) return;
    gdmini::shutdown_interned_variants();
}

} // namespace

extern "C" {

#if defined(_WIN32)
__declspec(dllexport)
#endif
GDExtensionBool ll_sim_library_init(
    GDExtensionInterfaceGetProcAddress p_get_proc_address,
    GDExtensionClassLibraryPtr p_library,
    GDExtensionInitialization* r_initialization
) {
    if (!gdmini::api().init(p_get_proc_address, p_library)) {
        return 0;
    }
    r_initialization->initialize = initialize_ll_sim_module;
    r_initialization->deinitialize = deinitialize_ll_sim_module;
    r_initialization->userdata = nullptr;
    r_initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    return 1;
}

} // extern "C"
