class Animal
  #: (String) -> void
  def initialize(a0)
    nil
  end
end

module Named
  #: () -> String
  def name
    +""
  end
end

class Dog < Animal
  include Named
  #: () -> Shop::Leash
  def bark
    Shop::Leash.new()
  end
end

module Shop
end

class Shop::Leash
  #: () -> Dog
  def dog
    Dog.new(+"")
  end
  #: () -> Shop::Tag
  def tag
    Shop::Tag.new()
  end
end

class Shop::Tag
end

class Shop::Collar
  #: () -> Shop::Leash
  def leash
    Shop::Leash.new()
  end
end
