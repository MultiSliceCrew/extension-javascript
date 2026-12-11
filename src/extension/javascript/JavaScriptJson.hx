package extension.javascript;

import haxe.Json;

class JavaScriptJson
{
	public static var maxDepth:Int = 16;

	public static function stringify(value:Dynamic):String
	{
		var buffer = new StringBuf();
		write(buffer, value, 0);
		return buffer.toString();
	}

	public static function parse(json:String):Dynamic
	{
		if (json == null || json.length == 0)
			return null;
		try
		{
			return Json.parse(json);
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}

	static function write(buffer:StringBuf, value:Dynamic, depth:Int):Void
	{
		if (value == null || depth > maxDepth)
		{
			buffer.add("null");
			return;
		}

		switch (Type.typeof(value))
		{
			case TBool:
				buffer.add(value ? "true" : "false");
			case TInt:
				buffer.add(Std.string(value));
			case TFloat:
				var number:Float = value;
				if (Math.isNaN(number) || !Math.isFinite(number))
					buffer.add("null");
				else
					buffer.add(Json.stringify(number));
			case TObject:
				writeObject(buffer, value, [for (field in Reflect.fields(value)) field], field -> Reflect.field(value, field), depth);
			case TClass(c):
				if (Std.isOfType(value, String))
					buffer.add(Json.stringify(value));
				else if (Std.isOfType(value, Array))
				{
					var list:Array<Dynamic> = value;
					buffer.add("[");
					for (i in 0...list.length)
					{
						if (i > 0)
							buffer.add(",");
						write(buffer, list[i], depth + 1);
					}
					buffer.add("]");
				}
				else if (Std.isOfType(value, haxe.ds.StringMap))
				{
					var map:haxe.ds.StringMap<Dynamic> = value;
					writeObject(buffer, value, [for (key in map.keys()) key], key -> map.get(key), depth);
				}
				else if (Std.isOfType(value, haxe.ds.IntMap))
				{
					var map:haxe.ds.IntMap<Dynamic> = value;
					writeObject(buffer, value, [for (key in map.keys()) Std.string(key)], key -> map.get(Std.parseInt(key)), depth);
				}
				else if (Std.isOfType(value, Date))
					buffer.add(Json.stringify(Std.string(value)));
				else
					buffer.add("null");
			case TEnum(_):
				buffer.add(Json.stringify(Std.string(value)));
			default:
				buffer.add("null");
		}
	}

	static function writeObject(buffer:StringBuf, owner:Dynamic, keys:Array<String>, read:String->Dynamic, depth:Int):Void
	{
		buffer.add("{");
		var first = true;
		for (key in keys)
		{
			var item:Dynamic = read(key);
			if (Reflect.isFunction(item))
				continue;
			if (!first)
				buffer.add(",");
			first = false;
			buffer.add(Json.stringify(key));
			buffer.add(":");
			write(buffer, item, depth + 1);
		}
		buffer.add("}");
	}
}
