#include "combat_core.hpp"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <condition_variable>
#include <functional>
#include <limits>
#include <mutex>
#include <numeric>
#include <thread>
#include <vector>

namespace godot {
namespace {

struct Hit {
    real_t fraction = 1;
    Vector3 normal;
    int32_t slot = -1;
    int32_t kind = 0;
};

struct Bounds {
    Vector3 low;
    Vector3 high;
};

struct Segment {
    Vector3 from;
    Vector3 direction;

    explicit Segment(const Vector3 &start, const Vector3 &end) :
            from(start), direction(end - start) {}
};

bool clip(const Segment &ray, const Bounds &bounds, real_t limit,
        real_t &entry, Vector3 &normal) {
    entry = 0;
    real_t exit = limit;
    for (int axis = 0; axis < 3; ++axis) {
        const real_t direction = ray.direction[axis];
        if (std::abs(direction) < 1e-8) {
            if (ray.from[axis] < bounds.low[axis] || ray.from[axis] > bounds.high[axis]) {
                return false;
            }
            continue;
        }
        const real_t first = (bounds.low[axis] - ray.from[axis]) / direction;
        const real_t second = (bounds.high[axis] - ray.from[axis]) / direction;
        const real_t enter_axis = std::min(first, second);
        if (enter_axis > entry) {
            entry = enter_axis;
            normal = Vector3();
            normal[axis] = direction > 0 ? -1 : 1;
        }
        exit = std::min(exit, std::max(first, second));
        if (entry > exit) {
            return false;
        }
    }
    return exit >= 0;
}

struct Box {
    Transform3D pose;
    Transform3D inverse;
    Vector3 half;
    Bounds world_bounds;
    int32_t slot;
};

class BoxTree {
    struct Branch {
        Bounds bounds;
        int32_t start = 0;
        int32_t end = 0;
        int32_t left = -1;
        int32_t right = -1;
    };
    std::vector<Box> boxes;
    std::vector<Branch> nodes;
    int32_t refits = 0;

    static Box make_box(const Transform3D &pose, const Vector3 &size, int32_t slot) {
        const Vector3 half = size * static_cast<real_t>(0.5);
        const Vector3 radius = pose.basis.get_column(0).abs() * half.x +
                pose.basis.get_column(1).abs() * half.y + pose.basis.get_column(2).abs() * half.z;
        return {pose, pose.affine_inverse(), half, {pose.origin - radius, pose.origin + radius}, slot};
    }

    int32_t build(int32_t start, int32_t end) {
        Branch branch;
        branch.start = start;
        branch.end = end;
        branch.bounds = boxes[start].world_bounds;
        for (int32_t i = start + 1; i < end; ++i) {
            branch.bounds.low = branch.bounds.low.min(boxes[i].world_bounds.low);
            branch.bounds.high = branch.bounds.high.max(boxes[i].world_bounds.high);
        }
        const int32_t index = static_cast<int32_t>(nodes.size());
        nodes.push_back(branch);
        if (end - start > 6) {
            const Vector3 dimensions = branch.bounds.high - branch.bounds.low;
            const int axis = dimensions.max_axis_index();
            const int32_t middle = (start + end) / 2;
            std::nth_element(boxes.begin() + start, boxes.begin() + middle, boxes.begin() + end,
                    [axis](const Box &left, const Box &right) {
                        if (left.pose.origin[axis] == right.pose.origin[axis]) {
                            return left.slot < right.slot;
                        }
                        return left.pose.origin[axis] < right.pose.origin[axis];
                    });
            const int32_t left = build(start, middle);
            const int32_t right = build(middle, end);
            nodes[index].left = left;
            nodes[index].right = right;
        }
        return index;
    }

    bool query(int32_t index, const Segment &ray, Hit &hit, int32_t kind, bool any) const {
        real_t entry;
        Vector3 normal;
        const Branch &branch = nodes[index];
        if (!clip(ray, branch.bounds, hit.fraction, entry, normal)) {
            return false;
        }
        if (branch.left >= 0) {
            const bool left_hit = query(branch.left, ray, hit, kind, any);
            if (left_hit && any) {
                return true;
            }
            return query(branch.right, ray, hit, kind, any) || left_hit;
        }
        bool found = false;
        for (int32_t i = branch.start; i < branch.end; ++i) {
            const Box &box = boxes[i];
            const Segment local(box.inverse.xform(ray.from), box.inverse.xform(ray.from + ray.direction));
            normal = Vector3();
            if (!clip(local, {-box.half, box.half}, hit.fraction, entry, normal)) {
                continue;
            }
            // Match the default engine ray policy for rays originating inside a shape.
            if (normal.is_zero_approx()) {
                continue;
            }
            if (entry == hit.fraction && hit.slot >= 0 &&
                    (kind > hit.kind || (kind == hit.kind && box.slot >= hit.slot))) {
                continue;
            }
            hit.fraction = entry;
            hit.normal = box.inverse.basis.transposed().xform(normal).normalized();
            hit.slot = box.slot;
            hit.kind = kind;
            found = true;
            if (any) {
                return true;
            }
        }
        return found;
    }

public:
    void assign(const Array &transforms, const PackedVector3Array &extents) {
        boxes.clear();
        nodes.clear();
        refits = 0;
        boxes.reserve(transforms.size());
        const Vector3 *sizes = extents.ptr();
        for (int32_t i = 0; i < transforms.size(); ++i) {
            boxes.push_back(make_box(transforms[i], sizes[i], i));
        }
        if (!boxes.empty()) {
            build(0, static_cast<int32_t>(boxes.size()));
        }
    }

    void update(const Array &transforms, const PackedVector3Array &extents) {
        if (boxes.size() != transforms.size() || refits >= 15) {
            assign(transforms, extents);
            return;
        }
        ++refits;
        const Vector3 *sizes = extents.ptr();
        for (Box &box : boxes) {
            const int32_t slot = box.slot;
            const Transform3D pose = transforms[slot];
            if (pose != box.pose || box.half * 2 != sizes[slot]) {
                box = make_box(pose, sizes[slot], slot);
            }
        }
        for (auto node = nodes.rbegin(); node != nodes.rend(); ++node) {
            if (node->left >= 0) {
                const Bounds &left = nodes[node->left].bounds;
                const Bounds &right = nodes[node->right].bounds;
                node->bounds = {left.low.min(right.low), left.high.max(right.high)};
            } else {
                node->bounds = boxes[node->start].world_bounds;
                for (int32_t i = node->start + 1; i < node->end; ++i) {
                    node->bounds.low = node->bounds.low.min(boxes[i].world_bounds.low);
                    node->bounds.high = node->bounds.high.max(boxes[i].world_bounds.high);
                }
            }
        }
    }

    bool cast(const Segment &ray, Hit &hit, int32_t kind, bool any = false) const {
        return !nodes.empty() && query(0, ray, hit, kind, any);
    }
};

class DecisionWorkers {
    std::vector<std::thread> threads;
    std::mutex mutex;
    std::condition_variable ready;
    std::condition_variable done;
    std::function<void(int32_t)> work;
    std::atomic<int32_t> cursor{0};
    int32_t count = 0;
    int32_t pending = 0;
    uint64_t generation = 0;
    bool stopping = false;

    void loop() {
        uint64_t observed = 0;
        std::unique_lock<std::mutex> lock(mutex);
        while (true) {
            ready.wait(lock, [&] { return stopping || generation != observed; });
            if (stopping) {
                return;
            }
            observed = generation;
            lock.unlock();
            consume();
            lock.lock();
            if (--pending == 0) {
                done.notify_one();
            }
        }
    }

    void consume() {
        constexpr int32_t batch = 4;
        for (int32_t start = cursor.fetch_add(batch, std::memory_order_relaxed);
                start < count; start = cursor.fetch_add(batch, std::memory_order_relaxed)) {
            for (int32_t slot = start; slot < std::min(start + batch, count); ++slot) {
                work(slot);
            }
        }
    }

public:
    ~DecisionWorkers() {
        {
            std::lock_guard<std::mutex> lock(mutex);
            stopping = true;
        }
        ready.notify_all();
        for (auto &thread : threads) {
            thread.join();
        }
    }

    void run(int32_t length, int32_t workers, const std::function<void(int32_t)> &function) {
        if (workers < 2 || length < 4) {
            for (int32_t i = 0; i < length; ++i) {
                function(i);
            }
            return;
        }
        // Start the pool once. Subsequent batches use the same workers.
        if (threads.empty()) {
            std::lock_guard<std::mutex> lock(mutex);
            for (int32_t i = 1; i < std::clamp(workers, 2, 4); ++i) {
                threads.emplace_back(&DecisionWorkers::loop, this);
            }
        }
        {
            std::lock_guard<std::mutex> lock(mutex);
            work = function;
            count = length;
            cursor.store(0, std::memory_order_relaxed);
            pending = static_cast<int32_t>(threads.size());
            ++generation;
        }
        ready.notify_all();
        consume();
        std::unique_lock<std::mutex> lock(mutex);
        done.wait(lock, [&] { return pending == 0; });
        work = {};
    }
};

} // namespace

struct BotCombatCore::State {
    BoxTree world;
    BoxTree bodies;
    DecisionWorkers workers;
};

BotCombatCore::BotCombatCore() : state(std::make_unique<State>()) {}
BotCombatCore::~BotCombatCore() = default;

void BotCombatCore::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_world", "transforms", "sizes"), &BotCombatCore::set_world);
    ClassDB::bind_method(D_METHOD("set_bodies", "transforms", "sizes"), &BotCombatCore::set_bodies);
    ClassDB::bind_method(D_METHOD("trace", "from", "to", "mask"), &BotCombatCore::trace);
    ClassDB::bind_method(D_METHOD("clear_sight", "from", "to"), &BotCombatCore::clear_sight);
    ClassDB::bind_method(D_METHOD("observe", "positions", "chests", "heads", "teams",
            "requests", "eye_height", "worker_count"), &BotCombatCore::observe);
    ClassDB::bind_method(D_METHOD("plan_motion", "positions", "goals", "fit", "speeds", "tactics",
            "delta", "spacing", "worker_count"), &BotCombatCore::plan_motion);
    ClassDB::bind_method(D_METHOD("plan_distant", "positions", "goals", "teams", "rolls",
            "delta", "worker_count"), &BotCombatCore::plan_distant);
}

void BotCombatCore::set_world(const Array &transforms, const PackedVector3Array &extents) {
    ERR_FAIL_COND(transforms.size() != extents.size());
    state->world.assign(transforms, extents);
}

void BotCombatCore::set_bodies(const Array &transforms, const PackedVector3Array &extents) {
    ERR_FAIL_COND(transforms.size() != extents.size());
    state->bodies.update(transforms, extents);
}

PackedFloat64Array BotCombatCore::trace(const Vector3 &from, const Vector3 &to, int32_t mask) const {
    Hit hit;
    const Segment ray(from, to);
    if (mask & 1) {
        state->world.cast(ray, hit, 1);
    }
    if (mask & 2) {
        state->bodies.cast(ray, hit, 2);
    }
    PackedFloat64Array result;
    if (hit.slot >= 0) {
        result.resize(6);
        double *values = result.ptrw();
        values[0] = hit.kind;
        values[1] = hit.slot;
        values[2] = hit.fraction;
        values[3] = hit.normal.x;
        values[4] = hit.normal.y;
        values[5] = hit.normal.z;
    }
    return result;
}

bool BotCombatCore::clear_sight(const Vector3 &from, const Vector3 &to) const {
    Hit hit;
    return !state->world.cast(Segment(from, to), hit, 1, true);
}

PackedInt32Array BotCombatCore::observe(const PackedVector3Array &positions,
        const PackedVector3Array &chests, const PackedVector3Array &heads,
        const PackedInt32Array &teams, const PackedInt32Array &requests,
        real_t eye_height, int32_t worker_count) {
    ERR_FAIL_COND_V(positions.size() != chests.size() || positions.size() != heads.size() ||
            positions.size() != teams.size(), PackedInt32Array());
    const auto *p = positions.ptr();
    const auto *c = chests.ptr();
    const auto *h = heads.ptr();
    const auto *team = teams.ptr();
    const auto *requested = requests.ptr();
    const int32_t size = static_cast<int32_t>(positions.size());
    PackedInt32Array result;
    result.resize(requests.size());
    int32_t *out = result.ptrw();
    state->workers.run(static_cast<int32_t>(requests.size()), worker_count, [&](int32_t index) {
        out[index] = -1;
        const int32_t watcher = requested[index];
        if (watcher < 0 || watcher >= size || team[watcher] < 0) {
            return;
        }
        const Vector3 eye = p[watcher] + Vector3(0, eye_height, 0);
        std::vector<std::pair<real_t, int32_t>> candidates;
        candidates.reserve(size);
        for (int32_t other = 0; other < size; ++other) {
            if (team[other] >= 0 && team[other] != team[watcher]) {
                candidates.emplace_back(eye.distance_squared_to(c[other]), other);
            }
        }
        std::sort(candidates.begin(), candidates.end());
        for (const auto &candidate : candidates) {
            const int32_t slot = candidate.second;
            if (clear_sight(eye, c[slot])) {
                out[index] = slot * 2;
                return;
            }
            if (clear_sight(eye, h[slot])) {
                out[index] = slot * 2 + 1;
                return;
            }
        }
    });
    return result;
}

PackedVector3Array BotCombatCore::plan_motion(const PackedVector3Array &positions,
        const PackedVector3Array &goals, const PackedInt32Array &fit,
        const PackedFloat64Array &speeds, const PackedVector3Array &tactics,
        real_t delta, real_t spacing, int32_t worker_count) {
    const int32_t count = static_cast<int32_t>(positions.size()) - 1;
    ERR_FAIL_COND_V(count < 0 || fit.size() != count || goals.size() != count ||
            speeds.size() != count || tactics.size() != count, PackedVector3Array());
    const Vector3 *position = positions.ptr();
    const Vector3 *goal = goals.ptr();
    const int32_t *valid = fit.ptr();
    const double *speed = speeds.ptr();
    const Vector3 *rules = tactics.ptr();
    PackedVector3Array result;
    result.resize(count * 3);
    Vector3 *out = result.ptrw();
    state->workers.run(count, worker_count, [&](int32_t slot) {
        out[slot * 3] = Vector3();
        out[slot * 3 + 1] = Vector3();
        const int32_t stance = static_cast<int32_t>(rules[slot].x);
        const bool expired = rules[slot].y <= delta;
        const bool suppressed = rules[slot].z > 0;
        int32_t action = 0;
        if (stance == 1 && expired) {
            action = 1; // Try to rise from cover.
        } else if (stance == 2) {
            action = suppressed ? 2 : (expired ? 3 : 0);
        }
        out[slot * 3 + 2] = Vector3(action, stance, rules[slot].z);
        if (!valid[slot] || !goal[slot].is_finite()) {
            return;
        }
        Vector3 offset = goal[slot] - position[slot];
        offset.y = 0;
        const real_t length = offset.length();
        if (length <= 0.15) {
            return;
        }
        const Vector3 motion = offset * (std::min(static_cast<real_t>(speed[slot]) * delta, length) / length);
        const Vector3 next = position[slot] + motion;
        Vector3 separation;
        for (int32_t other = 0; other <= count; ++other) {
            if (other == slot || (other < count && !valid[other])) {
                continue;
            }
            Vector3 away = next - position[other];
            if (std::abs(away.y) > 1.5) {
                continue;
            }
            away.y = 0;
            const real_t distance_squared = away.length_squared();
            if (distance_squared > 0.000001 && distance_squared < spacing * spacing) {
                const real_t distance = std::sqrt(distance_squared);
                separation += away * ((spacing - distance) / distance);
            }
        }
        out[slot * 3] = motion;
        out[slot * 3 + 1] = separation * (delta * 2);
    });
    return result;
}

PackedVector3Array BotCombatCore::plan_distant(const PackedVector3Array &positions,
        const PackedVector3Array &goals, const PackedInt32Array &teams,
        const PackedFloat64Array &rolls, real_t delta, int32_t worker_count) {
    const int32_t count = static_cast<int32_t>(positions.size());
    ERR_FAIL_COND_V(goals.size() != count || teams.size() != count || rolls.size() != count,
            PackedVector3Array());
    const Vector3 *position = positions.ptr();
    const Vector3 *goal = goals.ptr();
    const int32_t *team = teams.ptr();
    const double *roll = rolls.ptr();
    PackedVector3Array result;
    result.resize(count * 2);
    Vector3 *out = result.ptrw();
    state->workers.run(count, worker_count, [&](int32_t slot) {
        const Vector3 eye = position[slot] + Vector3(0, 1.5, 0);
        int32_t enemy = -1;
        real_t range_sq = 85 * 85;
        for (int32_t other = 0; other < count; ++other) {
            if (team[slot] == team[other]) {
                continue;
            }
            const Vector3 aim = position[other] + Vector3(0, 1.3, 0);
            const real_t distance_sq = eye.distance_squared_to(aim);
            if (distance_sq < range_sq && clear_sight(eye, aim)) {
                enemy = other;
                range_sq = distance_sq;
            }
        }
        Vector3 movement = goal[slot] - position[slot];
        movement.y = 0;
        if (enemy >= 0 && range_sq < 24 * 24) {
            movement = Vector3();
        }
        out[slot * 2] = position[slot] + movement.limit_length(static_cast<real_t>(2.0) * delta);
        const real_t distance = std::sqrt(range_sq);
        const real_t hit_probability = std::clamp((static_cast<real_t>(90) - distance) * .0015f,
                static_cast<real_t>(0.015), static_cast<real_t>(0.13));
        out[slot * 2 + 1] = Vector3(enemy, roll[slot] < hit_probability ? 1 : 0, distance);
    });
    return result;
}
} // namespace godot
