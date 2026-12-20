class Item
  def initialize(name, price)
    @name = name
    @price = price
  end
  def name = @name
  def price = @price * 2
  def cheap? = price < 100
end
