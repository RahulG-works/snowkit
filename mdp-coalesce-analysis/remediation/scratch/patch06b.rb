p = File.expand_path("../gen06.rb", __dir__); s = File.read(p)
s.sub!(%q|%(tag:"#{sgtag.(sg.strip)}")]|, %q|%(tag:"#{sgtag.(sg.strip)}"="true")]|) or abort "a"
s.sub!(%q|isel + (esel.empty? ? "" : " and not (#{esel})")|, %q|(esel.empty? ? isel : "(#{isel}) and not (#{esel})")|) or abort "b"
File.write(p, s)
