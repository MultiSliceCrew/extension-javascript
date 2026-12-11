#include "hxjavascript/HxJavaScript.h"

extern "C"
{
#include "quickjs.h"
}

#include <chrono>
#include <cstring>
#include <map>
#include <set>
#include <string>
#include <vector>

namespace hxjavascript
{
	struct Module
	{
		JSContext *context = nullptr;
		std::string name;
		std::set<std::string> builtins;
	};

	static JSRuntime *runtime = nullptr;
	static std::map<int, Module> modules;
	static int nextModule = 1;

	static CallHandler callHandler = nullptr;
	static LoadHandler loadHandler = nullptr;
	static PrintHandler printHandler = nullptr;

	static std::string lastResult;
	static std::string lastError;
	static std::string pendingValue;
	static std::string pendingError;
	static bool hasPendingValue = false;
	static bool hasPendingError = false;
	static std::string providedSource;
	static bool hasProvidedSource = false;

	static int timeLimit = 0;
	static int depth = 0;
	static std::chrono::steady_clock::time_point deadline;
	static bool interrupted = false;

	static const char *BOOTSTRAP = R"JS(
(function (global) {
	var timers = new Map();
	var nextTimer = 1;
	var now = 0;
	function add(fn, delay, repeat, args) {
		if (typeof fn !== 'function') return 0;
		var id = nextTimer++;
		var wait = Math.max(0, Number(delay) || 0) / 1000;
		timers.set(id, { fn: fn, at: now + wait, every: repeat ? Math.max(wait, 0.001) : -1, args: args });
		return id;
	}
	global.setTimeout = function (fn, delay) { return add(fn, delay, false, Array.prototype.slice.call(arguments, 2)); };
	global.setInterval = function (fn, delay) { return add(fn, delay, true, Array.prototype.slice.call(arguments, 2)); };
	global.clearTimeout = global.clearInterval = function (id) { timers.delete(id); };
	global.wait = function (seconds) { return new Promise(function (resolve) { add(resolve, (Number(seconds) || 0) * 1000, false, []); }); };
	global.timerCount = function () { return timers.size; };
	global.clearAllTimers = function () { timers.clear(); };
	global.__hx_tick = function (dt) {
		now += Number(dt) || 0;
		var error = null;
		var due = [];
		timers.forEach(function (timer, id) { if (timer.at <= now) due.push(id); });
		for (var i = 0; i < due.length; i++) {
			var timer = timers.get(due[i]);
			if (!timer) continue;
			if (timer.every >= 0) timer.at = now + timer.every; else timers.delete(due[i]);
			try { timer.fn.apply(global, timer.args); } catch (e) { if (error === null) error = e; }
		}
		if (error !== null) throw error;
		return timers.size;
	};
	var cache = {};
	global.require = function (name) {
		var key = String(name);
		if (Object.prototype.hasOwnProperty.call(cache, key)) return cache[key].exports;
		var source = __hx_load(key);
		if (source === null || source === undefined) throw new Error('Cannot find module ' + key);
		var module = { exports: {}, id: key };
		cache[key] = module;
		var factory = __hx_compile('(function (module, exports, require) {\n' + source + '\n})', key);
		factory.call(module.exports, module, module.exports, global.require);
		return module.exports;
	};
	function format(args) {
		var parts = [];
		for (var i = 0; i < args.length; i++) {
			var value = args[i];
			if (typeof value === 'string') parts.push(value);
			else if (value instanceof Error) parts.push(String(value) + (value.stack ? '\n' + value.stack : ''));
			else {
				try { var text = JSON.stringify(value); parts.push(text === undefined ? String(value) : text); }
				catch (e) { parts.push(String(value)); }
			}
		}
		return parts.join(' ');
	}
	function level(prefix) { return function () { __hx_print(prefix + format(arguments)); }; }
	global.console = { log: level(''), info: level(''), debug: level('[debug] '), warn: level('[warn] '), error: level('[error] '), trace: level('[trace] ') };
	global.print = level('');
})(globalThis);
)JS";

	static std::string toString(JSContext *ctx, JSValueConst value)
	{
		const char *text = JS_ToCString(ctx, value);
		std::string out = text ? text : "";
		if (text)
			JS_FreeCString(ctx, text);
		return out;
	}

	static std::string describeException(JSContext *ctx)
	{
		JSValue exception = JS_GetException(ctx);
		std::string message = toString(ctx, exception);
		if (interrupted)
			message = "InternalError: the script took too long and was stopped";
		if (JS_IsError(exception))
		{
			JSValue stack = JS_GetPropertyStr(ctx, exception, "stack");
			if (!JS_IsUndefined(stack) && !JS_IsNull(stack))
			{
				std::string trace = toString(ctx, stack);
				if (!trace.empty())
					message += "\n" + trace;
			}
			JS_FreeValue(ctx, stack);
		}
		JS_FreeValue(ctx, exception);
		interrupted = false;
		while (!message.empty() && (message.back() == '\n' || message.back() == ' ' || message.back() == '\r'))
			message.pop_back();
		return message;
	}

	static std::string stringify(JSContext *ctx, JSValueConst value)
	{
		if (JS_IsUndefined(value) || JS_IsFunction(ctx, value))
			return "null";
		JSValue json = JS_JSONStringify(ctx, value, JS_UNDEFINED, JS_UNDEFINED);
		if (JS_IsException(json))
		{
			JSValue ignored = JS_GetException(ctx);
			JS_FreeValue(ctx, ignored);
			return "null";
		}
		std::string out = JS_IsUndefined(json) ? "null" : toString(ctx, json);
		JS_FreeValue(ctx, json);
		return out;
	}

	static JSValue parse(JSContext *ctx, const char *json)
	{
		if (json == nullptr || json[0] == '\0')
			return JS_NULL;
		JSValue value = JS_ParseJSON(ctx, json, strlen(json), "<haxe>");
		if (JS_IsException(value))
		{
			JSValue ignored = JS_GetException(ctx);
			JS_FreeValue(ctx, ignored);
			return JS_NULL;
		}
		return value;
	}

	static int interruptHandler(JSContext *, void *)
	{
		if (timeLimit > 0 && depth > 0 && std::chrono::steady_clock::now() > deadline)
		{
			interrupted = true;
			return 1;
		}
		return 0;
	}

	struct Guard
	{
		Guard()
		{
			if (depth++ == 0)
			{
				deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(timeLimit);
				interrupted = false;
				JS_UpdateStackTop(runtime);
			}
		}
		~Guard()
		{
			depth--;
		}
	};

	static Module *find(int module)
	{
		auto it = modules.find(module);
		return it == modules.end() ? nullptr : &it->second;
	}

	static void drainJobs(JSContext *ctx)
	{
		JSContext *jobContext = nullptr;
		for (int i = 0; i < 10000; i++)
		{
			int status = JS_ExecutePendingJob(runtime, &jobContext);
			if (status == 0)
				break;
			if (status < 0 && jobContext != nullptr)
			{
				std::string message = describeException(jobContext);
				if (printHandler)
					printHandler(("[error] Uncaught (in promise) " + message).c_str());
			}
		}
		(void)ctx;
	}

	static JSValue hostCall(JSContext *ctx, JSValueConst, int argc, JSValueConst *argv, int magic, JSValueConst *)
	{
		if (callHandler == nullptr)
			return JS_ThrowInternalError(ctx, "Haxe functions are not available");
		JSValue list = JS_NewArray(ctx);
		for (int i = 0; i < argc; i++)
			JS_SetPropertyUint32(ctx, list, (uint32_t)i, JS_DupValue(ctx, argv[i]));
		std::string args = stringify(ctx, list);
		JS_FreeValue(ctx, list);

		std::string savedValue = pendingValue;
		std::string savedError = pendingError;
		bool savedHasValue = hasPendingValue;
		bool savedHasError = hasPendingError;
		hasPendingValue = false;
		hasPendingError = false;
		pendingValue.clear();
		pendingError.clear();

		callHandler(magic, args.c_str());

		bool failed = hasPendingError;
		std::string errorText = pendingError;
		std::string valueText = hasPendingValue ? pendingValue : std::string("null");

		pendingValue = savedValue;
		pendingError = savedError;
		hasPendingValue = savedHasValue;
		hasPendingError = savedHasError;

		JS_UpdateStackTop(runtime);
		if (failed)
			return JS_ThrowPlainError(ctx, "%s", errorText.c_str());
		return parse(ctx, valueText.c_str());
	}

	static JSValue hostPrint(JSContext *ctx, JSValueConst, int argc, JSValueConst *argv)
	{
		if (argc > 0 && printHandler)
			printHandler(toString(ctx, argv[0]).c_str());
		return JS_UNDEFINED;
	}

	static JSValue hostLoad(JSContext *ctx, JSValueConst, int argc, JSValueConst *argv)
	{
		if (argc < 1 || loadHandler == nullptr)
			return JS_NULL;
		std::string name = toString(ctx, argv[0]);
		hasProvidedSource = false;
		providedSource.clear();
		loadHandler(name.c_str());
		JS_UpdateStackTop(runtime);
		if (!hasProvidedSource)
			return JS_NULL;
		hasProvidedSource = false;
		return JS_NewStringLen(ctx, providedSource.data(), providedSource.size());
	}

	static JSValue hostCompile(JSContext *ctx, JSValueConst, int argc, JSValueConst *argv)
	{
		if (argc < 2)
			return JS_ThrowTypeError(ctx, "compile needs a source and a name");
		std::string source = toString(ctx, argv[0]);
		std::string name = toString(ctx, argv[1]);
		return JS_Eval(ctx, source.c_str(), source.size(), name.c_str(), JS_EVAL_TYPE_GLOBAL);
	}

	static std::set<std::string> globalNames(JSContext *ctx)
	{
		std::set<std::string> out;
		JSValue global = JS_GetGlobalObject(ctx);
		JSPropertyEnum *table = nullptr;
		uint32_t count = 0;
		if (JS_GetOwnPropertyNames(ctx, &table, &count, global, JS_GPN_STRING_MASK) == 0)
		{
			for (uint32_t i = 0; i < count; i++)
			{
				const char *name = JS_AtomToCString(ctx, table[i].atom);
				if (name)
				{
					out.insert(name);
					JS_FreeCString(ctx, name);
				}
			}
			JS_FreePropertyEnum(ctx, table, count);
		}
		JS_FreeValue(ctx, global);
		return out;
	}

	static bool validIdentifier(const char *name)
	{
		if (name == nullptr || name[0] == '\0')
			return false;
		for (const char *c = name; *c; c++)
		{
			bool ok = (*c >= 'a' && *c <= 'z') || (*c >= 'A' && *c <= 'Z') || *c == '_' || *c == '$' || (c != name && *c >= '0' && *c <= '9');
			if (!ok)
				return false;
		}
		return true;
	}

	static JSValue lookup(JSContext *ctx, const char *name)
	{
		JSValue global = JS_GetGlobalObject(ctx);
		JSAtom atom = JS_NewAtom(ctx, name);
		int present = JS_HasProperty(ctx, global, atom);
		JS_FreeAtom(ctx, atom);
		if (present > 0)
		{
			JSValue value = JS_GetPropertyStr(ctx, global, name);
			JS_FreeValue(ctx, global);
			return value;
		}
		JS_FreeValue(ctx, global);
		if (!validIdentifier(name))
			return JS_UNDEFINED;
		std::string probe = std::string("typeof ") + name + " === 'undefined' ? undefined : " + name;
		JSValue value = JS_Eval(ctx, probe.c_str(), probe.size(), "<haxe>", JS_EVAL_TYPE_GLOBAL);
		if (JS_IsException(value))
		{
			JSValue ignored = JS_GetException(ctx);
			JS_FreeValue(ctx, ignored);
			return JS_UNDEFINED;
		}
		return value;
	}

	bool init()
	{
		if (runtime != nullptr)
			return true;
		runtime = JS_NewRuntime();
		if (runtime == nullptr)
			return false;
		JS_SetMaxStackSize(runtime, 1024 * 1024);
		JS_SetInterruptHandler(runtime, interruptHandler, nullptr);
		return true;
	}

	void setHandlers(CallHandler call, LoadHandler load, PrintHandler print)
	{
		callHandler = call;
		loadHandler = load;
		printHandler = print;
	}

	int createModule(const char *name)
	{
		if (!init())
			return -1;
		JSContext *ctx = JS_NewContext(runtime);
		if (ctx == nullptr)
			return -1;
		JSValue global = JS_GetGlobalObject(ctx);
		JS_SetPropertyStr(ctx, global, "__hx_print", JS_NewCFunction(ctx, hostPrint, "__hx_print", 1));
		JS_SetPropertyStr(ctx, global, "__hx_load", JS_NewCFunction(ctx, hostLoad, "__hx_load", 1));
		JS_SetPropertyStr(ctx, global, "__hx_compile", JS_NewCFunction(ctx, hostCompile, "__hx_compile", 2));
		JS_FreeValue(ctx, global);

		Guard guard;
		JSValue boot = JS_Eval(ctx, BOOTSTRAP, strlen(BOOTSTRAP), "<haxe>", JS_EVAL_TYPE_GLOBAL);
		if (JS_IsException(boot))
		{
			lastError = describeException(ctx);
			JS_FreeContext(ctx);
			return -1;
		}
		JS_FreeValue(ctx, boot);

		int id = nextModule++;
		Module &module = modules[id];
		module.context = ctx;
		module.name = name ? name : "<javascript>";
		module.builtins = globalNames(ctx);
		return id;
	}

	void destroyModule(int module)
	{
		auto it = modules.find(module);
		if (it == modules.end())
			return;
		drainJobs(it->second.context);
		JS_FreeContext(it->second.context);
		modules.erase(it);
	}

	bool exec(int module, const char *source, const char *filename)
	{
		Module *m = find(module);
		if (m == nullptr)
		{
			lastError = "This script was closed";
			return false;
		}
		Guard guard;
		JSValue value = JS_Eval(m->context, source, strlen(source), filename ? filename : m->name.c_str(), JS_EVAL_TYPE_GLOBAL);
		if (JS_IsException(value))
		{
			lastError = describeException(m->context);
			return false;
		}
		lastResult = stringify(m->context, value);
		JS_FreeValue(m->context, value);
		drainJobs(m->context);
		return true;
	}

	bool eval(int module, const char *expression)
	{
		return exec(module, expression, "<eval>");
	}

	int call(int module, const char *name, const char *argsJson)
	{
		Module *m = find(module);
		if (m == nullptr)
		{
			lastError = "This script was closed";
			return -1;
		}
		JSContext *ctx = m->context;
		Guard guard;
		JSValue fn = lookup(ctx, name);
		if (!JS_IsFunction(ctx, fn))
		{
			JS_FreeValue(ctx, fn);
			return 0;
		}
		JSValue args = parse(ctx, argsJson);
		std::vector<JSValue> argv;
		if (JS_IsArray(args))
		{
			JSValue lengthValue = JS_GetPropertyStr(ctx, args, "length");
			int32_t length = 0;
			JS_ToInt32(ctx, &length, lengthValue);
			JS_FreeValue(ctx, lengthValue);
			for (int32_t i = 0; i < length; i++)
				argv.push_back(JS_GetPropertyUint32(ctx, args, (uint32_t)i));
		}
		JSValue global = JS_GetGlobalObject(ctx);
		JSValue value = JS_Call(ctx, fn, global, (int)argv.size(), argv.empty() ? nullptr : argv.data());
		JS_FreeValue(ctx, global);
		for (auto &arg : argv)
			JS_FreeValue(ctx, arg);
		JS_FreeValue(ctx, args);
		JS_FreeValue(ctx, fn);
		if (JS_IsException(value))
		{
			lastError = describeException(ctx);
			drainJobs(ctx);
			return -1;
		}
		lastResult = stringify(ctx, value);
		JS_FreeValue(ctx, value);
		drainJobs(ctx);
		return 1;
	}

	bool has(int module, const char *name)
	{
		Module *m = find(module);
		if (m == nullptr)
			return false;
		JSValue value = lookup(m->context, name);
		bool result = JS_IsFunction(m->context, value);
		JS_FreeValue(m->context, value);
		return result;
	}

	bool set(int module, const char *name, const char *json)
	{
		Module *m = find(module);
		if (m == nullptr)
		{
			lastError = "This script was closed";
			return false;
		}
		JSValue global = JS_GetGlobalObject(m->context);
		int status = JS_SetPropertyStr(m->context, global, name, parse(m->context, json));
		JS_FreeValue(m->context, global);
		if (status < 0)
		{
			lastError = describeException(m->context);
			return false;
		}
		return true;
	}

	const char *get(int module, const char *name)
	{
		Module *m = find(module);
		if (m == nullptr)
		{
			lastResult = "null";
			return lastResult.c_str();
		}
		JSValue value = lookup(m->context, name);
		lastResult = stringify(m->context, value);
		JS_FreeValue(m->context, value);
		return lastResult.c_str();
	}

	bool registerFunction(int module, const char *name, int id)
	{
		Module *m = find(module);
		if (m == nullptr)
		{
			lastError = "This script was closed";
			return false;
		}
		JSValue fn = JS_NewCFunctionData(m->context, hostCall, 0, id, 0, nullptr);
		JSValue global = JS_GetGlobalObject(m->context);
		int status = JS_SetPropertyStr(m->context, global, name, fn);
		JS_FreeValue(m->context, global);
		if (status < 0)
		{
			lastError = describeException(m->context);
			return false;
		}
		m->builtins.insert(name);
		return true;
	}

	const char *checkSyntax(const char *source, const char *filename)
	{
		lastError.clear();
		if (!init())
		{
			lastError = "JavaScript is not available";
			return lastError.c_str();
		}
		JSContext *ctx = JS_NewContext(runtime);
		if (ctx == nullptr)
		{
			lastError = "Could not create a JavaScript context";
			return lastError.c_str();
		}
		Guard guard;
		JSValue value = JS_Eval(ctx, source, strlen(source), filename ? filename : "<javascript>", JS_EVAL_TYPE_GLOBAL | JS_EVAL_FLAG_COMPILE_ONLY);
		if (JS_IsException(value))
			lastError = describeException(ctx);
		else
			JS_FreeValue(ctx, value);
		JS_FreeContext(ctx);
		return lastError.c_str();
	}

	const char *result()
	{
		return lastResult.c_str();
	}

	const char *error()
	{
		return lastError.c_str();
	}

	void returnValue(const char *json)
	{
		pendingValue = json ? json : "null";
		hasPendingValue = true;
	}

	void raiseError(const char *message)
	{
		pendingError = message ? message : "Error";
		hasPendingError = true;
	}

	void provideModule(const char *source)
	{
		providedSource = source ? source : "";
		hasProvidedSource = true;
	}

	void setTimeLimit(int milliseconds)
	{
		timeLimit = milliseconds < 0 ? 0 : milliseconds;
	}

	void setMemoryLimit(int megabytes)
	{
		if (init())
			JS_SetMemoryLimit(runtime, megabytes <= 0 ? (size_t)-1 : (size_t)megabytes * 1024 * 1024);
	}

	int collect()
	{
		if (runtime == nullptr)
			return 0;
		JSMemoryUsage before;
		JS_ComputeMemoryUsage(runtime, &before);
		JS_RunGC(runtime);
		JSMemoryUsage after;
		JS_ComputeMemoryUsage(runtime, &after);
		int64_t freed = before.obj_count - after.obj_count;
		return freed > 0 ? (int)freed : 0;
	}

	int runJobs(int module)
	{
		Module *m = find(module);
		if (m == nullptr)
			return 0;
		Guard guard;
		drainJobs(m->context);
		return 0;
	}

	double memoryUsage()
	{
		if (runtime == nullptr)
			return 0;
		JSMemoryUsage usage;
		JS_ComputeMemoryUsage(runtime, &usage);
		return (double)usage.memory_used_size;
	}

	const char *version()
	{
		static std::string text = std::string("QuickJS-ng ") + JS_GetVersion();
		return text.c_str();
	}

	const char *names(int module, bool callables)
	{
		lastResult = "[]";
		Module *m = find(module);
		if (m == nullptr)
			return lastResult.c_str();
		JSContext *ctx = m->context;
		std::set<std::string> all = globalNames(ctx);
		std::string out = "[";
		bool first = true;
		JSValue global = JS_GetGlobalObject(ctx);
		for (const std::string &name : all)
		{
			if (m->builtins.count(name) || name.rfind("__hx_", 0) == 0)
				continue;
			JSValue value = JS_GetPropertyStr(ctx, global, name.c_str());
			bool isFunction = JS_IsFunction(ctx, value);
			JS_FreeValue(ctx, value);
			if (isFunction != callables)
				continue;
			JSValue text = JS_NewStringLen(ctx, name.data(), name.size());
			std::string quoted = stringify(ctx, text);
			JS_FreeValue(ctx, text);
			if (!first)
				out += ",";
			first = false;
			out += quoted;
		}
		JS_FreeValue(ctx, global);
		out += "]";
		lastResult = out;
		return lastResult.c_str();
	}
}
