#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/vector2i.hpp>

#include <algorithm>
#include <cmath>
#include <map>
#include <vector>

namespace godot {

class BotNeighbourGrid : public RefCounted {
    GDCLASS(BotNeighbourGrid, RefCounted)

    static constexpr real_t cell_size = 12.0;
    PackedVector3Array positions;
    PackedVector3Array chests;
    PackedInt32Array teams;
    std::map<Vector2i, std::vector<int32_t>> cells;

    static Vector2i cell_at(const Vector3 &position) {
        return Vector2i(static_cast<int32_t>(std::floor(position.x / cell_size)),
                static_cast<int32_t>(std::floor(position.z / cell_size)));
    }

protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("rebuild", "positions", "chests", "teams"), &BotNeighbourGrid::rebuild);
        ClassDB::bind_method(D_METHOD("nearby", "center", "radius"), &BotNeighbourGrid::nearby);
        ClassDB::bind_method(D_METHOD("sight_order", "eye", "team"), &BotNeighbourGrid::sight_order);
    }

public:
    void rebuild(const PackedVector3Array &new_positions, const PackedVector3Array &new_chests,
            const PackedInt32Array &new_teams) {
        ERR_FAIL_COND(new_positions.size() != new_chests.size() || new_positions.size() != new_teams.size());
        positions = new_positions;
        chests = new_chests;
        teams = new_teams;
        cells.clear();
        for (int32_t slot = 0; slot < positions.size(); ++slot) {
            cells[cell_at(positions[slot])].push_back(slot);
        }
    }

    PackedInt32Array nearby(const Vector3 &center, real_t radius) const {
        const Vector3 extent(radius, 0, radius);
        const Vector2i first = cell_at(center - extent);
        const Vector2i last = cell_at(center + extent);
        const real_t radius_squared = radius * radius;
        std::vector<int32_t> slots;
        for (int32_t x = first.x; x <= last.x; ++x) {
            for (int32_t z = first.y; z <= last.y; ++z) {
                const auto cell = cells.find(Vector2i(x, z));
                if (cell == cells.end()) {
                    continue;
                }
                for (const int32_t slot : cell->second) {
                    const Vector3 offset = positions[slot] - center;
                    if (offset.x * offset.x + offset.z * offset.z <= radius_squared) {
                        slots.push_back(slot);
                    }
                }
            }
        }
        std::sort(slots.begin(), slots.end());
        PackedInt32Array result;
        for (const int32_t slot : slots) {
            result.append(slot);
        }
        return result;
    }

    PackedInt32Array sight_order(const Vector3 &eye, int32_t team) const {
        struct Target {
            real_t distance_squared;
            int32_t slot;
        };
        std::vector<Target> targets;
        targets.reserve(chests.size());
        for (int32_t slot = 0; slot < chests.size(); ++slot) {
            if (teams[slot] != team && teams[slot] >= 0) {
                targets.push_back({eye.distance_squared_to(chests[slot]), slot});
            }
        }
        std::sort(targets.begin(), targets.end(), [](const Target &left, const Target &right) {
            if (left.distance_squared == right.distance_squared) {
                return left.slot < right.slot;
            }
            return left.distance_squared < right.distance_squared;
        });
        PackedInt32Array result;
        result.resize(targets.size());
        int32_t *out = result.ptrw();
        for (size_t i = 0; i < targets.size(); ++i) {
            out[i] = targets[i].slot;
        }
        return result;
    }
};

} // namespace godot
