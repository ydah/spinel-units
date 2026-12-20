class Item
  def initialize(name, price)
    @name = name
    @price = price
  end
  def name = @name
  def price = @price
  def cheap? = price < 100
end
