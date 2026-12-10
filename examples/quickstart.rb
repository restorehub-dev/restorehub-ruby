# frozen_string_literal: true

# RESTOREHUB_API_KEY=rh_... ruby -Ilib examples/quickstart.rb
require "restorehub"

client = Restorehub::Client.new

me = client.api_keys.me
puts "Key scopes: #{me.dig('data', 'scopes').inspect}"

client.servers.list.fetch("data", []).each do |server|
  puts "#{server['id']}  #{server['name']}"
end

begin
  client.servers.create({ guildId: "123456789012345678" })
rescue Restorehub::PlanLimitError => e
  puts "Upgrade needed (#{e.code}): #{e.upgrade_url}"
rescue Restorehub::PermissionDeniedError => e
  puts "Missing scope: #{e.required_scope}"
end
