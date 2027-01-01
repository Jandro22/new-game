#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <memory>

namespace godot {

class BotCombatCore : public RefCounted {
    GDCLASS(BotCombatCore, RefCounted)
    struct State;
    std::unique_ptr<State> state;

protected:
    static void _bind_methods();

public:
    BotCombatCore();
    ~BotCombatCore();
    void set_world(const Array &transforms, const PackedVector3Array &extents);
    void set_bodies(const Array &transforms, const PackedVector3Array &extents);
    PackedFloat64Array trace(const Vector3 &from, const Vector3 &to, int32_t mask) const;
    bool clear_sight(const Vector3 &from, const Vector3 &to) const;
    PackedInt32Array observe(const PackedVector3Array &positions,
            const PackedVector3Array &chests, const PackedVector3Array &heads,
            const PackedInt32Array &teams, const PackedInt32Array &requests,
            real_t eye_height, int32_t worker_count);
    PackedVector3Array plan_motion(const PackedVector3Array &positions,
            const PackedVector3Array &goals, const PackedInt32Array &fit,
            const PackedFloat64Array &speeds, const PackedVector3Array &tactics,
            real_t delta, real_t spacing, int32_t worker_count);
    PackedVector3Array plan_distant(const PackedVector3Array &positions,
            const PackedVector3Array &goals, const PackedInt32Array &teams,
            const PackedFloat64Array &rolls, real_t delta, int32_t worker_count);
};

} // namespace godot
