#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

#include "neighbour_grid.hpp"

namespace godot {

class BotCoreSmoke : public RefCounted {
    GDCLASS(BotCoreSmoke, RefCounted)

protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("answer"), &BotCoreSmoke::answer);
    }

public:
    int answer() const {
        return 42;
    }
};

void initialize_smoke(ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
        GDREGISTER_CLASS(BotCoreSmoke);
        GDREGISTER_CLASS(BotNeighbourGrid);
    }
}

void uninitialize_smoke(ModuleInitializationLevel) {}

} // namespace godot

extern "C" GDExtensionBool GDE_EXPORT bot_core_smoke_init(
        GDExtensionInterfaceGetProcAddress get_proc_address,
        GDExtensionClassLibraryPtr library,
        GDExtensionInitialization *initialization) {
    godot::GDExtensionBinding::InitObject binding(get_proc_address, library, initialization);
    binding.register_initializer(godot::initialize_smoke);
    binding.register_terminator(godot::uninitialize_smoke);
    binding.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
    return binding.init();
}
