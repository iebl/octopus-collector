FROM ruby:3.3-alpine

WORKDIR /app

COPY Gemfile Gemfile.lock* ./
RUN bundle config set without 'test' && bundle install

COPY app ./app

CMD ["ruby", "app/main.rb"]
