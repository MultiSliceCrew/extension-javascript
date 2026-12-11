# extension-javascript

Run JavaScript scripts (`.js`) in Haxe games on Windows, macOS, Linux, Android and iOS. The [QuickJS-ng](https://github.com/quickjs-ng/quickjs) engine (modern JavaScript: `let`, classes, arrow functions, `async`/`await`, Promises, Map, Set, Proxy and more) is compiled into the hxcpp build, so there is nothing else to install.

Scripts run in a sandbox: they cannot open files, start programs or use the network. They only reach what the game gives them.

## Install

```
haxelib git extension-javascript https://github.com/MultiSliceCrew/extension-javascript
```

```xml
<haxelib name="extension-javascript" />
```

## Usage

```haxe
import extension.javascript.JavaScript;
import extension.javascript.JavaScriptScript;

JavaScript.timeLimit = 3000;
JavaScript.loader = name -> Assets.exists('assets/scripts/$name.js') ? Assets.getText('assets/scripts/$name.js') : null;
JavaScript.onPrint = line -> Log.info(line);

var script = new JavaScriptScript("mods/cool/scripts/song.js");
script.onError = message -> Log.error(message);
script.register("playSound", args -> { FlxG.sound.play(args[0]); return null; });
script.registerObject("player", player);
script.set("difficulty", "hard");
script.execute(source);

script.call("onNoteHit", [noteId, isSustain]);
script.update(elapsed);
script.close();
```

```js
const utils = require("utils");
let combo = 0;

function onNoteHit(id, sustain) {
	combo++;
	if (combo % 50 === 0) playSound("confirm");
}

async function onCreate() {
	console.log("Hello from", difficulty);
	await wait(1.5);
	player.health = 2;
}

setInterval(() => console.log("combo", combo), 1000);
```

## API

| Member | What it does |
| --- | --- |
| `JavaScript.init()` | Starts the engine. Called on its own when a script opens. |
| `JavaScript.timeLimit` | Stops a script that runs longer than this many milliseconds in one call. `0` turns it off. |
| `JavaScript.memoryLimit` | Megabytes that all scripts together can use. `0` means no limit. |
| `JavaScript.loader` | Gives the source of a module for `require(name)`. Without it, `require` reads files on desktop. |
| `JavaScript.onPrint` | Receives `console.log`, `console.warn` (with `[warn]`), `console.error` (with `[error]`) and `print`. |
| `JavaScript.checkSyntax(source)` | Returns the syntax error, or `null`. |
| `JavaScript.run(source)` | Runs a source once and returns the error, or `null`. |
| `JavaScript.broadcast(name, args)` | Calls a function on every open script that has it. |
| `JavaScript.updateAll(elapsed)` / `closeAll()` | Updates or closes every open script. |
| `script.execute(source)` | Runs code in the script. Top level functions, `var`, `let` and `const` stay in the script. |
| `script.call(name, args)` | Calls a function and returns its result. Returns `null` when the function does not exist. |
| `script.exists(name)` | Whether a function exists. |
| `script.get(name)` / `set(name, value)` | Reads and writes variables. Values pass as JSON: numbers, strings, booleans, arrays, objects and maps. |
| `script.eval(expression)` | Runs an expression and returns the value. |
| `script.register(name, callback)` | Makes a Haxe function callable from JavaScript. A Haxe exception becomes a JavaScript error. |
| `script.registerObject(name, object)` | Gives the script a live Haxe object: reading and writing fields and calling methods go to the object. |
| `script.update(elapsed)` | Runs `setTimeout`, `setInterval` and `wait` timers. Returns how many are waiting. |
| `script.functions()` / `variables()` | The names the script defined. |
| `script.reload(source)` | Runs new source in a fresh context, keeping the registered functions and objects. |
| `script.close()` | Frees the script. |

Inside scripts there are `setTimeout`, `setInterval`, `clearTimeout`, `clearInterval`, `clearAllTimers`, `timerCount`, `wait(seconds)` (a Promise for `await`), `require` with `module.exports`, `console` and `print`. Promises and `async` functions run right after each call.

Errors come with the file, line and column of every frame.

## License

MIT. QuickJS-ng is MIT licensed, see `project/lib/quickjs/LICENSE`.
