# Contributing

1. `bundle install`
2. Endpoint code is generated. Don't edit `lib/restorehub/generated.rb` by hand: update
   `openapi/openapi.json` (copy from `https://api.restorehub.net/api/v1/openapi.json`) and run
   `script/generate`. Method names come from the path rule in `script/generate`; add an entry to
   `OVERRIDES` there when a name reads badly.
3. `bundle exec rake` must pass (rspec + rubocop). Tests stub HTTP and never hit the network.
4. Add a CHANGELOG entry and open a pull request.
