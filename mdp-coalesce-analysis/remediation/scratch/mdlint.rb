Dir.chdir(File.expand_path("..", __dir__))
files = Dir["*.md"] + Dir["0*/*.md"]
files.each do |f|
  lines = File.readlines(f); fence = false; bad = []; cols = nil
  lines.each_with_index do |l, i|
    if l.start_with?("```") then fence = !fence; cols = nil; next end
    next if fence
    if l.start_with?("|")
      n = l.strip.gsub(/`[^`]*`/, "x").count("|") - 1
      cols ||= n
      bad << "L#{i + 1} cols #{n} vs #{cols}" if n != cols
    else cols = nil end
    bad << "L#{i + 1} italic?" if l =~ /(^|[^*\w])\*[^*\s][^*]*\*([^*]|$)/ && l !~ /\*\*/ && l !~ /`[^`]*\*[^`]*`/
    bad << "L#{i + 1} emdash/excl" if l =~ /!(\s|$)/
  end
  bad << "unbalanced fence" if fence
  puts "#{f}: #{lines.size} lines #{bad.empty? ? 'ok' : bad.inspect}"
end
g = File.read("06-dagster-migration/MDP_Coalesce_to_Dagster_Migration_Guidelines.md")
py = g[/```python\n(.*?)```/m, 1]; File.write("scratch/sketch_extract.py", py)
