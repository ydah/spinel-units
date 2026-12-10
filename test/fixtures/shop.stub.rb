class Item
  #: (String, Integer) -> void
  def initialize(a0, a1)
    nil
  end
  #: () -> String
  def name
    +""
  end
  #: () -> Integer
  def price
    0
  end
end

class Cart
  #: () -> void
  def initialize
    nil
  end
  #: (Item) -> Cart
  def add(a0)
    self
  end
  #: () -> Array[Item]
  def items
    [Item.new(+"", 0)]
  end
  #: () -> Integer
  def total
    0
  end
  #: () { (Item) -> void } -> nil
  def each_item
    yield Item.new(+"", 0)
    nil
  end
  #: () -> Hash[Symbol, String]
  def tags
    { :a => +"" }
  end
  #: () -> bool
  def empty?
    true
  end
  #: (Integer) -> Cart
  def self.make(a0)
    Cart.new()
  end
end
