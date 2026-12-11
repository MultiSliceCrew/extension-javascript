import extension.javascript.JavaScript;
import extension.javascript.JavaScriptScript;

class Player
{
	public var health:Float = 1;
	public var name:String = "bf";

	public function new() {}

	public function hurt(amount:Float):Float
	{
		health -= amount;
		return health;
	}
}

class Main
{
	static var failures:Int = 0;

	static function check(label:String, value:Dynamic, expected:Dynamic):Void
	{
		final ok = Std.string(value) == Std.string(expected);
		if (!ok)
			failures++;
		Sys.println('${ok ? "ok  " : "FAIL"} $label: $value');
	}

	static function main()
	{
		Sys.println(JavaScript.version);
		JavaScript.timeLimit = 500;
		JavaScript.loader = name -> name == "util" ? "module.exports = { twice: function (x) { return x * 2; } };" : null;
		final lines:Array<String> = [];
		JavaScript.onPrint = line -> lines.push(line);

		final script = new JavaScriptScript("test.js");
		script.onError = message -> Sys.println("error: " + message);
		final player = new Player();
		script.register("getSongName", _ -> "Bopeebo");
		script.registerFunction("add3", (a:Float, b:Float, c:Float) -> a + b + c);
		script.registerObject("player", player);
		script.set("config", {speed: 2.5, tags: ["a", "b"]});

		check("execute", script.execute("
var hits = 0;
let combo = 0;
const util = require('util');
function onNoteHit(id, sustain) { hits++; combo++; return 'hit ' + id; }
function twice(x) { return util.twice(x); }
function useHost() { return getSongName() + ' ' + add3(1, 2, 3); }
function hurtPlayer() { player.hurt(0.25); player.name = 'pico'; return player.health; }
function speed() { return config.speed * 2; }
async function intro() { console.log('intro start'); await wait(1); console.log('intro end'); return true; }
setInterval(function () { hits += 100; }, 500);
console.log('loaded', { combo: combo });
"), true);
		check("call", script.call("onNoteHit", [3, false]), "hit 3");
		check("get var", script.get("hits"), 1);
		check("get let", script.get("combo"), 1);
		check("require", script.call("twice", [21]), 42);
		check("host functions", script.call("useHost"), "Bopeebo 6");
		check("object", script.call("hurtPlayer"), 0.75);
		check("object field", player.name, "pico");
		check("set", script.call("speed"), 5);
		check("exists", script.exists("onNoteHit") && !script.exists("missing"), true);
		check("missing call", script.call("missing"), null);
		script.call("intro");
		check("timers", script.update(0.6), 2);
		check("interval", script.get("hits"), 101);
		script.update(0.5);
		check("prints", lines.join(" | "), 'loaded {"combo":0} | intro start | intro end');
		check("functions", script.functions().join(","), "hurtPlayer,intro,onNoteHit,speed,twice,useHost");
		check("variables", script.variables().join(","), "config,hits");
		check("eval", script.eval("[1, 2, 3].map(x => x * 2)"), [2, 4, 6]);
		check("runtime error", script.execute("nope();"), false);
		check("error message", StringTools.startsWith(script.lastError, "ReferenceError: nope is not defined"), true);
		check("syntax", JavaScript.checkSyntax("function (", "bad.js") != null, true);
		check("syntax ok", JavaScript.checkSyntax("let a = 1;"), null);
		check("time limit", script.execute("while (true) {}"), false);
		check("still works", script.call("twice", [2]), 4);
		check("broadcast", JavaScript.broadcast("onNoteHit", [1]).length, 1);
		check("reload", script.reload("function onNoteHit() { return getSongName(); }") && script.call("onNoteHit") == "Bopeebo", true);
		script.close();
		check("closed", script.call("onNoteHit"), null);
		check("run", StringTools.startsWith(JavaScript.run("throw new Error('boom')"), "Error: boom"), true);
		Sys.println(failures == 0 ? "all passed" : '$failures failed');
		Sys.exit(failures == 0 ? 0 : 1);
	}
}
