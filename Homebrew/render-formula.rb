#!/usr/bin/env ruby
require "digest"

version, archive = ARGV
unless ARGV.length == 2 && version.match?(/\A\d+\.\d+\.\d+\z/) && File.file?(archive)
  abort "Usage: ruby Homebrew/render-formula.rb VERSION SOURCE_ARCHIVE.tar.gz"
end
template = File.read(File.join(__dir__, "zone-vibe-mic-guard.rb.in"))
puts template.gsub("@VERSION@", version).gsub("@SHA256@", Digest::SHA256.file(archive).hexdigest)
