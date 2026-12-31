# Shared loader. Reads the extracted Coalesce export read-only.
require "yaml"; require "json"; require "csv"; require "set"; require "fileutils"
BASE = File.expand_path("..", __dir__)
ROOT = File.join(BASE, "extracted/mdp-coalesce-repo-main")
OUT  = __dir__
def layer(loc)
  case loc when /\ARAW_|\ALEGACY_/ then "Raw" when /\AENRICHED_/ then "Enriched" when /\ATRANSFORM_/ then "Transform"
  when /\ACURATED_/ then "Curated" when /\ADP_/ then "DataProduct" else "Other" end
end
class N
  attr_reader :op, :id, :file
  def initialize(doc, file); @op = doc["operation"]; @id = doc["id"]; @file = file; end
  def loc; @op["locationName"].to_s; end
  def name; @op["name"].to_s; end
  def key; "#{loc}.#{name}"; end
  def layer; ::Object.send(:layer, loc); end
  def sql; @op["type"] == "sourceInput" ? "Source" : @op["sqlType"].to_s; end
  def mat; @op["materializationType"].to_s; end
  def cfg; @op["config"] || {}; end
  def desc; @op["description"].to_s.strip; end
  def cols; @op.dig("metadata", "columns") || []; end
  def colnames; cols.map { |c| c["name"].to_s }; end
  def sm; @op.dig("metadata", "sourceMapping") || []; end
  def deps; sm.flat_map { |s| (s["dependencies"] || []).map { |d| "#{d["locationName"]}.#{d["nodeName"]}" } }.uniq; end
  def joins; sm.map { |s| s.dig("join", "joinCondition").to_s }; end
  def bk; cols.select { |c| c["isBusinessKey"] == true }.map { |c| c["name"] }; end
  def sk; cols.select { |c| c["isSurrogateKey"] == true }.map { |c| c["name"] }; end
  def ct; cols.select { |c| c["isChangeTracking"] == true }.map { |c| c["name"] }; end
  def dim?; sql == "25"; end
  def fact?; %w[26 56].include?(sql); end
  def transforms(colname); c = cols.find { |x| x["name"] == colname }; c ? (c["sourceColumnReferences"] || []).map { |s| s["transform"].to_s } : []; end
end
def load_nodes
  h = {}
  Dir.glob(File.join(ROOT, "nodes", "*.yml")).sort.each { |f| n = N.new(YAML.load_file(f), File.basename(f)); h[n.key] = n }
  h
end
def env_map(env = "EDW_PROD-106")
  YAML.load_file(File.join(ROOT, "environments", "#{env}.yml"))["mappingDefinitions"]
end
def freq(a); a.group_by { |x| x }.map { |k, v| [k, v.length] }.sort_by { |k, v| [-v, k.to_s] }.to_h; end

# ---------- shared helpers added for the remediation generators ----------
def q(id); '"' + id.to_s.gsub('"', '""') + '"'; end
def phys(loc, name, map); m = map[loc] or raise "no mapping for #{loc}"; [m["database"], m["schema"], name].map { |x| q(x) }.join("."); end
def physn(node, map); phys(node.loc, node.name, map); end
def norm(s); s.to_s.upcase.gsub(/[^A-Z0-9]/, ""); end
def dimlike?(n); n.layer == "Curated" && (n.dim? || (n.sql == "32" && n.name =~ /\ADIM/)); end
# column index: [node id, column id] => [node, column hash]
def col_index(nodes)
  ix = {}; nodes.each_value { |n| n.cols.each { |c| r = c["columnReference"] || {}; ix[[r["stepCounter"], r["columnCounter"]]] = [n, c] } }; ix
end
# Walk column lineage upstream from (node, column name) until a Curated dimension-like column is reached.
def trace_to_dim(node, colname, ix, max = 8)
  start = node.cols.find { |c| c["name"] == colname } or return []
  seen = Set.new; hits = []; frontier = [[node, start, 0]]
  until frontier.empty?
    n, c, d = frontier.shift
    (c["sourceColumnReferences"] || []).each do |s|
      (s["columnReferences"] || []).each do |r|
        k = [r["stepCounter"], r["columnCounter"]]; next if seen.include?(k); seen << k
        tgt = ix[k] or next
        tn, tc = tgt
        if dimlike?(tn) && tn.key != node.key then hits << [tn, tc["name"], d + 1]
        elsif d + 1 < max then frontier << [tn, tc, d + 1] end
      end
    end
  end
  hits
end
def keycol?(dim, col); dim.sk.include?(col) || col =~ /KEY\z/i; end
