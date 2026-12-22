# frozen_string_literal: true

require 'fileutils'

# Gera, no diretório atual, o esqueleto de um cliente de API sobre o Drasil.
install_folder = ARGV[0] or abort('usage: install.rb <install folder>')

print 'Enter gem namespace (ex: my_gem): '
gem_namespace = $stdin.gets.to_s.strip

# O namespace vira caminho de arquivo e nome de módulo: só snake_case.
unless gem_namespace.match?(/\A[a-z][a-z0-9_]*\z/)
  abort("Invalid namespace #{gem_namespace.inspect}: use snake_case letters, digits and underscores (ex: my_gem)")
end

module_name = gem_namespace.split('_').map(&:capitalize).join
replacements = {
  '{{GEM_MODULE}}' => module_name,
  '{{GEM_NAMESPACE}}' => gem_namespace,
  '{{GEM_ENV}}' => gem_namespace.upcase
}

render = lambda do |template, destination|
  if File.exist?(destination)
    puts "Skip #{destination} (already exists)"
    next
  end

  contents = File.read(File.join(install_folder, 'templates', template))
  replacements.each { |placeholder, value| contents = contents.gsub(placeholder, value) }

  FileUtils.mkdir_p(File.dirname(destination))
  File.write(destination, contents)
  puts "Add #{destination}"
end

copy = lambda do |source, destination|
  if File.exist?(destination)
    puts "Skip #{destination} (already exists)"
    next
  end

  FileUtils.mkdir_p(File.dirname(destination))
  FileUtils.copy(File.join(install_folder, source), destination)
  puts "Add #{destination}"
end

render.call('gem_name.template', "lib/#{gem_namespace}.rb")
render.call('default_parser.template', "lib/#{gem_namespace}/parsers/default_parser.rb")
render.call('base.template', "lib/#{gem_namespace}/resources/base.rb")
render.call('example.template', "lib/#{gem_namespace}/resources/example.rb")
render.call('spec_helper.template', 'spec/spec_helper.rb')

copy.call('match_fixture.rb', 'spec/support/match_fixture.rb')
copy.call('mock_helper.rb', 'spec/support/mock_helper.rb')
copy.call('.rspec', '.rspec')

%w[spec/fixtures spec/resources].each { |folder| FileUtils.mkdir_p(folder) }
