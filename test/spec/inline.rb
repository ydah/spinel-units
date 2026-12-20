class Item
  def initialize(name, price)
    @name = name
    @price = price
  end

  def price = @price

  def cheap? = price < 100

  def self.zero
    0
  end
end

module Scoring
  def score(xs) = xs.sum { |x| x * 2 }
end
