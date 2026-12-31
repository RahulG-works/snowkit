require "yaml"
require "csv"

base = ENV.fetch("MDP_ANALYSIS_BASE", File.expand_path(__dir__))
root = File.join(base, "extracted/mdp-coalesce-repo-main")
nodes = CSV.read(File.join(base, "inventory/nodes.csv"), headers: true)

Dir["#{root}/jobs/*.yml"].sort.each do |file|
  job = YAML.load_file(file)
  %w[includeSelector excludeSelector].each do |kind|
    job[kind].to_s.scan(/\{([^{}]*)\}/).flatten.each do |body|
      next if body =~ /\bsubgraph\s*:/i

      location = body[/\blocation\s*:\s*["']?([^\s},"']+)/i, 1]
      name = body[/\bname\s*:\s*["']?([^\s},"']+)/i, 1]
      unless name
        name = body.strip.sub(/\A\+/, "").sub(/\+\z/, "").strip
          .sub(/\A["']/, "").sub(/["']\z/, "")
      end
      next if name.to_s.empty? || name.include?("*")

      matches = nodes.select do |node|
        node["name"].casecmp?(name) &&
          (!location || node["location"].casecmp?(location))
      end
      if matches.empty?
        puts [job["name"], kind, location, name, body.strip].join(" | ")
      end
    end
  end
end