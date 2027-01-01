#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

#include "combat_core.hpp"
#include "neighbour_grid.hpp"

namespace godot {

static void initialize_bot_core(ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
        GDREGISTER_CLASS(BotNeighbourGrid);
        GDREGISTER_CLASS(BotCombatCore);
    }
}

static void uninitialize_bot_core(ModuleInitializationLevel) {}

} // namespace godot

extern "C" GDExtensionBool GDE_EXPORT bot_core_init(
        GDExtensionInterfaceGetProcAddress get_proc_address,
        GDExtensionClassLibraryPtr library,
        GDExtensionInitialization *initialization) {
    godot::GDExtensionBinding::InitObject binding(get_proc_address, library, initialization);
    binding.register_initializer(godot::initialize_bot_core);
    binding.register_terminator(godot::uninitialize_bot_core);
    binding.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
    return binding.init();
}
