
-- A simple and ergonomic text bufferer for profiling values
-- SPDX-License-Identifier: CC0-1.0

--!strict
--!optimize 2
--!native

type valid = string | number | boolean | Vector3
export type value = valid | {[string]: value, __format: string?, __order: {string}}

const NEW_LINE = '\n'
const TAB = '\t'
const FIELD_SEPARATOR = ': '
const EMPTY_STRING = ''

const MARK_BEGIN = EMPTY_STRING --'<mark color="#000000">'
const MARK_END = EMPTY_STRING --'</mark>'
const BUFFER = table.create<<string>>(32)

table.insert(BUFFER, MARK_BEGIN)

const function write_string(str: string): ()
	table.insert(BUFFER, str)
end

const function write_tabs(n: number): ()
	for i = 1, n do table.insert(BUFFER, TAB) end
end

const function write_field(name: string, value: value, level: number): ()
	if typeof(value) == "table" then
		write_tabs(level)
		write_string(name)
		write_string(FIELD_SEPARATOR)
		write_string(NEW_LINE)

		const format = value.__format
		const order = value.__order

		if order then
			for _, metaname: string in order do
				const metavalue = value[metaname]
				if not metaname then continue end
				const fmt_metavalue = if format then string.format(format, metavalue) else metavalue
				write_field(metaname, fmt_metavalue, level + 1)
			end
		else
			for metaname: string, metavalue: value in value do
				if metaname == "__format" then continue end
				const fmt_metavalue = if format then string.format(format, metavalue) else metavalue
				write_field(metaname, fmt_metavalue, level + 1)
			end
		end
	else
		write_tabs(level)
		write_string(name)
		write_string(FIELD_SEPARATOR)
		write_string(tostring(value))
		write_string(NEW_LINE)
	end
end

const function WRITE(name: string, value: value): ()
	write_field(name, value, 0)
end

const function FLUSH(): (string)
	table.insert(BUFFER, MARK_END)
	const render = table.concat(BUFFER, EMPTY_STRING)
	table.clear(BUFFER)
	table.insert(BUFFER, MARK_BEGIN)
	return render
end

return {
	write = WRITE,
	flush = FLUSH,
}