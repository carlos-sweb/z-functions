const std = @import("std");
const testing = std.testing;
const zfunctions = @import("zfunctions");
const zparser = @import("zparser");
const zstatements = @import("zstatements");
const helpers = @import("helpers.zig");

test "a function expression nested deep inside another expression" {
    try helpers.parseExprAndCheck("f(() => 1, 1 + 2)", {}, struct {
        fn check(_: void, node: *zparser.Node) !void {
            try testing.expect(node.data == .call);
            try testing.expect(node.data.call.args[0].data == .function_like);
        }
    }.check);
}

test "IIFE end to end" {
    try helpers.parseExprAndCheck("(function(){ return 1; })()", {}, struct {
        fn check(_: void, node: *zparser.Node) !void {
            try testing.expect(node.data == .call);
        }
    }.check);
}

test "a ternary holding a function expression in one branch" {
    try helpers.parseExprAndCheck("a ? function(){} : b", {}, struct {
        fn check(_: void, node: *zparser.Node) !void {
            try testing.expect(node.data == .conditional);
            try testing.expect(node.data.conditional.consequent.data == .function_like);
        }
    }.check);
}

test "curried arrows nest and right-associate naturally" {
    try helpers.parseExprAndCheck("a => b => a + b", {}, struct {
        fn check(_: void, node: *zparser.Node) !void {
            const outer = zfunctions.asFunctionNode(node.data.function_like);
            try testing.expect(outer.body == .expression);
            try testing.expect(outer.body.expression.data == .function_like);
            const inner = zfunctions.asFunctionNode(outer.body.expression.data.function_like);
            try testing.expectEqualStrings("b", inner.params.items[0].pattern.identifier.name);
        }
    }.check);
}

test "async function and class static block with using / await using" {
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    // Valid async function with await using + for (await using of of [])
    {
        const p = try zfunctions.Parser.init(arena,
            \\async function f() {
            \\  await using x = null;
            \\  for (await using of of []) {}
            \\}
        );
        const prog = try p.parseProgram();
        const fn_node = zfunctions.asFunctionNode(prog[0].data.function_declaration);
        const stmts = fn_node.body.block.data.block;
        try testing.expectEqual(zstatements.VariableKind.await_using, stmts[0].data.variable.kind);
        try testing.expectEqual(zstatements.VariableKind.await_using, stmts[1].data.for_stmt.head.for_of.binding.declared.kind);
    }

    // Valid: nested non-async arrow inside class static block allows `using await = null;`
    {
        const p = try zfunctions.Parser.init(arena, "class C { static { (() => { using await = null; }); } }");
        _ = try p.parseProgram();
    }

    // Invalid: direct `using await = null;` inside class static block
    {
        const p = try zfunctions.Parser.init(arena, "class C { static { using await = null; } }");
        if (p.parseProgram()) |_| {
            return error.TestUnexpectedResult;
        } else |_| {}
    }

    // Invalid: `await using` inside non-async function nested inside async function
    {
        const p = try zfunctions.Parser.init(arena, "async function f() { function g() { await using x = null; } }");
        if (p.parseProgram()) |_| {
            return error.TestUnexpectedResult;
        } else |_| {}
    }
}
