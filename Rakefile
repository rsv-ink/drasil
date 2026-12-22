# frozen_string_literal: true

require 'bundler/gem_tasks'
require 'rspec/core/rake_task'
require 'rubocop/rake_task'
require 'bundler/audit/task'

Dir.glob('lib/tasks/**/*.rake').each { |r| load r }

RSpec::Core::RakeTask.new(:spec)
RuboCop::RakeTask.new
Bundler::Audit::Task.new

namespace :spec do
  desc 'Roda a suite do exemplo contra este checkout da gem'
  task :example do
    Dir.chdir('examples/payments_api_client') do
      # Usa o Gemfile em vigor (o do CI pode ser o de gemfiles/), nunca o do exemplo.
      gemfile = ENV.fetch('BUNDLE_GEMFILE', File.expand_path('Gemfile', __dir__))
      sh({ 'BUNDLE_GEMFILE' => File.expand_path(gemfile, __dir__) }, 'bundle exec rspec')
    end
  end
end

desc 'Tudo o que o CI roda: testes, exemplo, lint e avisos de dependencias'
task ci: %i[spec spec:example rubocop bundle:audit]

task default: %i[spec rubocop]
