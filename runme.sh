#!/bin/bash

# Currently running in Ruby 3.1.2 on RVM environment
bundle exec jekyll serve --host 0.0.0.0 --port "${HTTP_PORT:-8081}"
