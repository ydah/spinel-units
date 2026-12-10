o_item = Item.new(+"", 0)
o_item.name
o_item.price
o_cart = Cart.new()
o_cart.add(Item.new(+"", 0))
o_cart.items
o_cart.total
o_cart.each_item { |*xs| xs }
o_cart.tags
o_cart.empty?
Cart.make(0)
