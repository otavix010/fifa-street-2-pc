// Hooks for default.xbe. A strong definition replaces the recompiled function at that address, for example:
//
// #include "xdk/hle.h"
//
// X86_EXTERN_FUNC(__imp__sub_00012345);
// X86_FUNC(sub_00012345) {
//     __imp__sub_00012345(ctx, base);  // the original
// }

#ifndef NOMINMAX
#define NOMINMAX
#endif
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#include <atomic>
#include <cstdlib>
#include <initializer_list>
#include <iterator>

#include "core/log.h"
#include "cpu/x86_ops.h"

namespace {
// calls the game's function at va as the game does (ecx for a method, stack arguments pushed right to left) on the
// guest stack below the hook's frame, and puts every register back after it; returns eax
uint32_t GameCall(X86Context& ctx, uint8_t* base, uint32_t va, uint32_t ecx, std::initializer_list<uint32_t> args) {
    const X86Context saved = ctx;
    for (auto it = std::rbegin(args); it != std::rend(args); ++it) X86_PUSH32(*it);
    X86_PUSH32(0u);  // the callee's ret pops it; nothing jumps there
    ctx.ecx = ecx;
    x86_icall(ctx, base, va);
    uint32_t eax = ctx.eax;
    ctx = saved;
    return eax;
}
}  // namespace

// The scene of a match (vtable 0x2C1260, the object the reports call "Player 822DA880") gets its stadium camera at
// [scene+0x62C] from sub_000F2490, which sub_000F1790 fills with a 0x1EC object it builds with sub_00086A00 while it
// loads the stadium ("FifastCameraPosition"). When that load stops early the field stays null, and sub_0013F1A0, which
// the scene's constructor sub_000AA7C0 calls right after (0xAB33F), reads [[scene+0x62C]+0x48] with no check
// (0x13F1E9: reports 1516, 1517 and 1521, all the same player, at 105 s, 503 s and 2729 s). [[hook]] at 0x13F1E3 in
// config/game.toml: a scene without one gets a camera the game's own way, its allocator sub_0015B660 and the
// constructor sub_00086A00, so every later reader finds the fields and pointers it expects (a block of zeros got past
// 0x13F1E9 and then crashed 5 s later on a pointer inside it, bench of 27/11). FS2_TEST_NO_SCENE_CAMERA=1 drops the
// camera the game made, for the bench.
void FifaSceneCamera(X86Context& ctx, uint8_t* base) {
    uint32_t scene = ctx.ecx;
    static const bool test = std::getenv("FS2_TEST_NO_SCENE_CAMERA") != nullptr;
    if (test && X86_MEM32(scene + 0x62Cu)) {
        LOGR("FS2_TEST_NO_SCENE_CAMERA: dropping the camera %08X of scene %08X", X86_MEM32(scene + 0x62Cu), scene);
        X86_MEM32(scene + 0x62Cu) = 0;
    }
    if (X86_MEM32(scene + 0x62Cu)) return;
    uint32_t camera = GameCall(ctx, base, 0x15B660u, ctx.ecx, {0x1ECu, 0x08u, 0u});
    if (camera) camera = GameCall(ctx, base, 0x86A00u, camera, {});
    static std::atomic<uint32_t> told{0};
    if (told.fetch_add(1) < 8)
        LOGR("Scene %08X has no stadium camera (+0x62C null): %s %08X, reports 1516/1517/1521", scene,
             camera ? "made a default one at" : "could not make one,", camera);
    if (camera) X86_MEM32(scene + 0x62Cu) = camera;
}

// sub_0004FBA0 (from the player's constructor sub_000AA7C0 by way of sub_00050ED0) scales the player's body matrix by
// the "cpfa" block of cpfa%04d.xsh, which [player+0x62C] holds by the appearance id. With a third party roster that
// block was never loaded and 0x4FDE6 read through a null pointer (reports 550/551). [[hook]] at 0x4FDE0 in
// config/game.toml: true skips to 0x4FEDA, the path the game takes for any other [player+0x5AC], so the matrix keeps
// the zeros 0x4FD3E..0x4FDCC stored.
bool FifaCpfaMissing(X86Context& ctx, uint8_t* base) {
    uint32_t player = ctx.eax;
    if (X86_MEM32(player + 0x62Cu)) return false;
    static std::atomic<bool> told{false};
    if (!told.exchange(true))
        LOGR("Player %08X has no appearance block (+0x62C null, +0x5AC %u): scale skipped, reports 550/551", player,
             X86_MEM32(player + 0x5ACu));
    return true;
}

// The scene's constructor queues the stadium's load ([0x33CC10], sub_000EA950) and waits in sub_000E1960 until the queue's
// two lists, "reading" at +4 and "ready" at +0x3C, are both empty. The callback of a finished read (sub_000EA740; the same
// code for [0x33CC0C] in sub_000EA6E0) runs on the file thread: it takes the element off the first list, then puts it on
// the second. Between the two both are empty, and a wait that looked right then went on with the load still to be done:
// every field the stadium fills stayed null ([scene+0x624], [scene+0x62C]...), and the first reader crashed (reports 1675,
// 1516/1517/1521, 550/551). The console's single core all but hid it. The moves under way are counted, and the wait only
// ends with none, looking at the lists once more after that (a move that ended since has its element on the second).
// FS2_TEST_QUEUE_GAP=<ms>, for the bench, holds the element between the lists; FS2_TEST_QUEUE_OLD=1 waits the old way.
namespace {
std::atomic<int> g_moving{0};
}

void FifaMoveBegin(X86Context&, uint8_t*) { g_moving.fetch_add(1); }

void FifaMoveBetween(X86Context& ctx, uint8_t*) {
    static const int gap = std::getenv("FS2_TEST_QUEUE_GAP") ? std::atoi(std::getenv("FS2_TEST_QUEUE_GAP")) : 0;
    if (!gap) return;
    LOGR("FS2_TEST_QUEUE_GAP: element %08X held %d ms between the lists, thread %lu", ctx.eax, gap, GetCurrentThreadId());
    Sleep(gap);
}

void FifaMoveEnd(X86Context&, uint8_t*) { g_moving.fetch_sub(1); }

// at the wait's way out, ebx the first list and edi the second; true goes back to its first check
bool FifaStillLoading(X86Context& ctx, uint8_t* base) {
    static const bool old = std::getenv("FS2_TEST_QUEUE_OLD") != nullptr;
    static const bool bench = std::getenv("FS2_TEST_QUEUE_GAP") != nullptr;
    bool moving = g_moving.load() != 0;
    bool waits = moving || X86_MEM32(ctx.ebx) || X86_MEM32(ctx.edi);
    if (bench && !waits) LOGR("load queue %08X empty, thread %lu", ctx.ebx - 4, GetCurrentThreadId());
    if (!waits) return false;
    static std::atomic<uint32_t> told{0};
    if (told.fetch_add(1) < 4)
        LOGR("Load queue %08X looked empty with an element between its lists: %s (report 1675)", ctx.ebx - 4,
             old ? "left the old way" : "waiting for it");
    if (old) return false;
    if (moving) Sleep(0);
    return true;
}
